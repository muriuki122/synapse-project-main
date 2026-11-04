# app/core/queue.py
import json
import sqlite3
import os  # <-- Import the os module
from datetime import datetime, timedelta
from typing import Optional, Dict, Any

class TaskQueue:
    def __init__(self, db_path: str):
        self.db_path = db_path
        self._init_db()

    def _init_db(self):
        # --- START OF NEW CODE ---
        # Get the absolute path to the database file
        db_file_path = os.path.abspath(self.db_path.replace("sqlite:///", ""))
        # Get the directory of the database file
        db_dir = os.path.dirname(db_file_path)
        # Create the directory if it doesn't exist
        os.makedirs(db_dir, exist_ok=True)
        # --- END OF NEW CODE ---
        
        conn = sqlite3.connect(db_file_path) # Use the absolute path here
        cursor = conn.cursor()
        cursor.execute("""
        CREATE TABLE IF NOT EXISTS tasks (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            task_type TEXT NOT NULL,
            payload TEXT NOT NULL,
            status TEXT NOT NULL DEFAULT 'pending',
            attempts INTEGER DEFAULT 0,
            next_retry_at TIMESTAMP,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            error_message TEXT
        )
        """)
        conn.commit()
        conn.close()

    # ... (the rest of the TaskQueue class remains the same)
    def add_task(self, task_type: str, payload: Dict[str, Any]):
        # Use the same absolute path logic for consistency
        db_file_path = os.path.abspath(self.db_path.replace("sqlite:///", ""))
        conn = sqlite3.connect(db_file_path)
        cursor = conn.cursor()
        cursor.execute(
            "INSERT INTO tasks (task_type, payload, next_retry_at) VALUES (?, ?, ?)",
            (task_type, json.dumps(payload), datetime.utcnow())
        )
        conn.commit()
        conn.close()

    def get_next_task(self) -> Optional[Dict[str, Any]]:
        db_file_path = os.path.abspath(self.db_path.replace("sqlite:///", ""))
        conn = sqlite3.connect(db_file_path)
        cursor = conn.cursor()
        try:
            # BEGIN IMMEDIATE makes the select-and-claim atomic, so two workers
            # cannot both process the same task.
            conn.execute("BEGIN IMMEDIATE")
            now = datetime.utcnow().strftime("%Y-%m-%d %H:%M:%S.%f")
            cursor.execute(
                "SELECT id, task_type, payload, attempts FROM tasks "
                "WHERE status = 'pending' "
                "AND (next_retry_at IS NULL OR datetime(next_retry_at) <= datetime(?)) "
                "ORDER BY created_at ASC LIMIT 1",
                (now,)
            )
            task = cursor.fetchone()

            if task:
                task_id, task_type, payload, attempts = task
                cursor.execute(
                    "UPDATE tasks SET status = 'processing' WHERE id = ?",
                    (task_id,)
                )
                conn.commit()
                return {
                    "id": task_id,
                    "type": task_type,
                    "payload": json.loads(payload),
                    "attempts": attempts
                }

            conn.commit()
            return None
        finally:
            conn.close()

    def complete_task(self, task_id: int):
        db_file_path = os.path.abspath(self.db_path.replace("sqlite:///", ""))
        conn = sqlite3.connect(db_file_path)
        cursor = conn.cursor()
        cursor.execute(
            "UPDATE tasks SET status = 'completed' WHERE id = ?",
            (task_id,)
        )
        conn.commit()
        conn.close()

    def fail_task(self, task_id: int, error_message: str, max_attempts: int = 10):
        db_file_path = os.path.abspath(self.db_path.replace("sqlite:///", ""))
        conn = sqlite3.connect(db_file_path)
        cursor = conn.cursor()
        try:
            cursor.execute("SELECT attempts FROM tasks WHERE id = ?", (task_id,))
            row = cursor.fetchone()
            attempts = int(row[0] or 0) if row else 0

            if attempts >= max_attempts:
                cursor.execute(
                    "UPDATE tasks SET status = 'failed', error_message = ? WHERE id = ?",
                    (error_message, task_id)
                )
            else:
                delay_seconds = (15 * (2 ** attempts))
                next_retry_time = datetime.utcnow() + timedelta(seconds=delay_seconds)

                cursor.execute(
                    "UPDATE tasks SET status = 'pending', attempts = attempts + 1, "
                    "next_retry_at = ?, error_message = ? WHERE id = ?",
                    (next_retry_time.strftime("%Y-%m-%d %H:%M:%S.%f"), error_message, task_id)
                )
            conn.commit()
        finally:
            conn.close()

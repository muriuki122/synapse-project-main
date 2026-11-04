# app/workers/worker.py

# --- START OF NEW CODE ---
import os
from dotenv import load_dotenv
from pathlib import Path

# Get the absolute path to the project root directory.
# This works reliably no matter how the script is run.
PROJECT_ROOT = Path(__file__).resolve().parent.parent.parent
# Construct the full path to the .env file in the project root.
ENV_FILE = PROJECT_ROOT / ".env"

# Load the environment variables from the specific .env file.
# This is the most reliable way to ensure the variables are loaded.
load_dotenv(dotenv_path=ENV_FILE)
# --- END OF NEW CODE ---

import asyncio
import json
import time
import logging
from datetime import datetime

from app.core.queue import TaskQueue
from app.core.config import settings
from app.services.etims_integration import (
    process_submission,
    requeue_due_submissions,
)

# Setup logging
logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')
logger = logging.getLogger(__name__)

async def process_task(task):
    """Calls the appropriate service based on task type."""
    task_id = task['id']
    payload = task['payload']
    
    try:
        if task['type'] == 'send_invoice':
            logger.info(f"Processing task {task_id}: send_invoice")
            # Keep PDF/email dependencies out of the eTIMS worker startup path.
            from app.services import invoice_service
            
            # 1. Save initial record to DB
            invoice_id = invoice_service.save_invoice_to_db(payload, status="processing")
            
            # 2. Generate PDF
            pdf_content = await invoice_service.generate_pdf_invoice(payload)
            
            # 3. Send Email
            await invoice_service.send_email_with_invoice(
                to_email=payload['customer_email'],
                subject=f"Your Invoice from {settings.app_name} #{invoice_id}",
                pdf_content=pdf_content,
                invoice_id=invoice_id
            )
            
            # 4. Update DB status to 'sent'
            # (For simplicity, you could add a function in invoice_service for this)
            
            logger.info(f"Task {task_id} completed successfully.")
            return True

        if task['type'] == 'etims_submit':
            submission_id = payload.get('submission_id')
            if not submission_id:
                raise ValueError('etims_submit task is missing submission_id')
            logger.info(f"Processing task {task_id}: etims_submit {submission_id}")
            result = await process_submission(str(submission_id))
            logger.info(
                f"eTIMS submission {submission_id} finished with status {result}"
            )
            return True
            
    except Exception as e:
        logger.error(f"Task {task_id} failed: {e}")
        # The queue will handle the retry logic
        raise e

def main():
    logger.info("Background worker started...")
    queue = TaskQueue(settings.queue_db_url)
    
    while True:
        try:
            requeue_due_submissions()
        except Exception:
            logger.exception("Could not recover due eTIMS retries")
        task = queue.get_next_task()
        if task:
            try:
                # Run the async task
                asyncio.run(process_task(task))
                queue.complete_task(task['id'])
            except Exception as e:
                queue.fail_task(
                    task['id'],
                    str(e),
                    max_attempts=settings.etims_max_attempts,
                )
        else:
            # No tasks, wait for a bit before checking again
            time.sleep(5)

if __name__ == "__main__":
    main()

# synapse backend/app/core/database.py

import os
from sqlalchemy import create_engine, inspect, text
from sqlalchemy.ext.declarative import declarative_base
from sqlalchemy.orm import sessionmaker
from dotenv import load_dotenv

load_dotenv() # Load variables from .env file

# DATABASE_URL should look like:
# "postgresql+psycopg2://user:password@postgresserver/db"
DATABASE_URL = os.getenv("DATABASE_URL")

# Production fix: SQLAlchemy requires +psycopg2 driver in the URL
if DATABASE_URL:
    if DATABASE_URL.startswith("postgres://"):
        DATABASE_URL = DATABASE_URL.replace("postgres://", "postgresql+psycopg2://", 1)
    elif DATABASE_URL.startswith("postgresql://") and "+psycopg2" not in DATABASE_URL:
        DATABASE_URL = DATABASE_URL.replace("postgresql://", "postgresql+psycopg2://", 1)

# Create the SQLAlchemy engine
if not DATABASE_URL:
    print("CRITICAL ERROR: DATABASE_URL environment variable is NOT SET!")
    # Provide a dummy URL to prevent immediate crash, though it will fail later
    engine = create_engine("sqlite:///:memory:") 
else:
    print(f"Connecting to database: {DATABASE_URL[:20]}...") 
    engine = create_engine(DATABASE_URL)

# Create a configured "Session" class
# Each instance of this class will be a database session.
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)

# Create a Base class for our declarative models
# All your database models will inherit from this Base.
Base = declarative_base()

# Dependency to get a DB session for each request
def get_db():
    """
    Dependency function to get a database session.
    This will be used in your API endpoints.
    """
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


# --- THIS IS THE NEW FUNCTION YOU NEED ---
def init_db():
    """
    Initializes the database by creating all tables.
    This function should be called on application startup.
    """
    # Import all your models here to ensure they are registered with Base
    # This is crucial! Base.metadata.create_all needs to know about the models.
    # We use an absolute import for clarity and reliability.
    from app.models.models import (
        EtimsConfiguration,
        EtimsSubmission,
        Invoice,
        InvoiceItem,
        User,
    )

    print("Initializing database and creating tables...")
    try:
        # Create all tables in the database.
        Base.metadata.create_all(bind=engine)
        _ensure_etims_columns()
        print("Database tables created successfully.")
    except Exception as e:
        print(f"CRITICAL ERROR during database init: {e}")
        raise e


def _ensure_etims_columns(bind=None) -> None:
    """Add new eTIMS/invoice columns to databases created before this release.

    ``create_all`` creates missing tables but never alters existing ones. This
    additive compatibility step keeps SQLite development databases and older
    PostgreSQL deployments working without deleting or rewriting business data.
    Alembic remains the authoritative migration path for production.
    """
    additions = {
        "etims_configurations": {
            "integration_method": "VARCHAR(16) NOT NULL DEFAULT 'OSCU'",
            "connection_state": "VARCHAR(32) NOT NULL DEFAULT 'INCOMPLETE'",
            "taxpayer_name": "VARCHAR(160)",
            "branch_name": "VARCHAR(120)",
            "device_id": "VARCHAR(64)",
            "sdc_id": "VARCHAR(64)",
            "mrc_no": "VARCHAR(64)",
            "cmc_key_encrypted": "TEXT",
            "sign_key_encrypted": "TEXT",
            "intrl_key_encrypted": "TEXT",
            "last_verified_at": "TIMESTAMP",
        },
        "invoices": {
            "client_kra_pin": "VARCHAR(11)",
        },
        "invoice_items": {
            "kra_item_code": "VARCHAR(64)",
            "kra_item_class_code": "VARCHAR(32)",
            "kra_unit_code": "VARCHAR(8)",
        },
        "etims_submissions": {
            "internal_data": "TEXT",
        },
    }

    target_engine = bind or engine
    inspector = inspect(target_engine)
    existing_tables = set(inspector.get_table_names())
    with target_engine.begin() as connection:
        for table_name, columns in additions.items():
            if table_name not in existing_tables:
                continue
            existing_columns = {
                column["name"] for column in inspector.get_columns(table_name)
            }
            for column_name, sql_type in columns.items():
                if column_name in existing_columns:
                    continue
                connection.execute(
                    text(
                        f'ALTER TABLE "{table_name}" '
                        f'ADD COLUMN "{column_name}" {sql_type}'
                    )
                )

# synapse backend/app/core/database.py

import os
from sqlalchemy import create_engine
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
    from app.models.models import User, Invoice, InvoiceItem

    print("Initializing database and creating tables...")
    try:
        # Create all tables in the database.
        Base.metadata.create_all(bind=engine)
        print("Database tables created successfully.")
    except Exception as e:
        print(f"CRITICAL ERROR during database init: {e}")
        raise e

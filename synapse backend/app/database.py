# synapse backend/app/database.py

import os
from sqlalchemy import create_engine
from sqlalchemy.ext.declarative import declarative_base
from sqlalchemy.orm import sessionmaker
from dotenv import load_dotenv

# Load environment variables from a .env file
# This is where your DATABASE_URL will be stored securely
load_dotenv()

# Get the database URL from environment variables
# It should look like: "postgresql+psycopg2://user:password@host:port/dbname"
DATABASE_URL = os.getenv("DATABASE_URL")

# Create the SQLAlchemy engine
# The engine is the starting point for any SQLAlchemy application.
# "echo=True" will log all the SQL statements generated (good for debugging).
# Set it to False in production.
engine = create_engine(DATABASE_URL, echo=True)

# Create a configured "Session" class
# The sessionmaker creates a factory for new Session objects.
# autocommit=False is crucial: it means we must call session.commit() to save changes.
# autoflush=False is also important: it means we must call session.flush() to send
# changes to the database transaction before committing.
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)

# Create a Base class for our declarative models
# All of our database models (like User, Invoice) will inherit from this Base.
# This is how SQLAlchemy knows to map them to database tables.
Base = declarative_base()


# Dependency to get a DB session for each request
# This is a standard FastAPI pattern. It ensures that every API endpoint
# that depends on this function will receive a database session.
# The 'yield' statement ensures the session is properly closed after the request is handled.
def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()

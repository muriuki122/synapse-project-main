import os
import sys
from datetime import datetime, timedelta
from passlib.context import CryptContext

# Add the project root to the Python path
sys.path.append(os.path.dirname(os.path.realpath(__file__)))

from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker

# Load environment variables from .env file
from dotenv import load_dotenv
load_dotenv()

# Import your models and database setup
from app.core.database import Base
from app.models.user import User
from app.models.invoice import Invoice, InvoiceItem

# --- Create a local password hasher ---
# This avoids any potential issues with the app's security module
pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")

def get_local_password_hash(password: str) -> str:
    return pwd_context.hash(password)

def seed_database():
    """
    Seeds the database with sample data.
    """
    # Get the database URL from the environment
    database_url = os.getenv("DATABASE_URL")
    if not database_url:
        print("ERROR: DATABASE_URL not found in .env file")
        return

    print("Connecting to the database...")
    engine = create_engine(database_url)
    
    # Create a session to interact with the database
    SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
    db = SessionLocal()

    try:
        print("Seeding data...")

        # --- Create a sample user ---
        # The password for this user will be 'password123'
        password_to_hash = 'password123'
        print(f"Hashing password: '{password_to_hash}'")
        hashed_password = get_local_password_hash(password_to_hash)
        print(f"Hashed successfully.")

        sample_user = User(
            email='john.doe@example.com',
            password_hash=hashed_password
        )
        db.add(sample_user)
        db.commit()  # Commit to get the user ID
        db.refresh(sample_user) # Refresh the object to get the DB-generated ID
        print(f"Created user: {sample_user.email}")

        # --- Create sample invoices for the user ---
        invoice1 = Invoice(
            user_id=sample_user.id,
            public_id='zXy9kLmN',
            client_name='ABC Corp',
            currency='USD',
            notes='Initial deposit for website redesign.',
            total_cents=250000,
            created_at=datetime.utcnow() - timedelta(days=10)
        )
        db.add(invoice1)

        invoice2 = Invoice(
            user_id=sample_user.id,
            public_id='pQr7sTuV',
            client_name='Global Solutions Inc.',
            currency='USD',
            notes='Monthly retainer for consulting.',
            total_cents=450000,
            created_at=datetime.utcnow() - timedelta(days=5)
        )
        db.add(invoice2)

        invoice3 = Invoice(
            user_id=sample_user.id,
            public_id='wXy4zAbC',
            client_name='Startup LLC',
            currency='USD',
            notes='New company logo and brand guide.',
            total_cents=180000,
            created_at=datetime.utcnow() - timedelta(days=2)
        )
        db.add(invoice3)
        
        # Commit all invoices at once
        db.commit()
        db.refresh(invoice1)
        db.refresh(invoice2)
        db.refresh(invoice3)
        print("Created 3 invoices.")

        # --- Create invoice items ---
        # Items for Invoice 1
        db.add(InvoiceItem(invoice_id=invoice1.id, description='UI/UX Design Mockups', quantity=1, unit_price_cents=150000))
        db.add(InvoiceItem(invoice_id=invoice1.id, description='Frontend Development (10 hours)', quantity=10, unit_price_cents=10000))
        
        # Items for Invoice 2
        db.add(InvoiceItem(invoice_id=invoice2.id, description='Strategic Planning Session', quantity=5, unit_price_cents=50000))
        db.add(InvoiceItem(invoice_id=invoice2.id, description='Market Analysis Report', quantity=1, unit_price_cents=200000))

        # Items for Invoice 3
        db.add(InvoiceItem(invoice_id=invoice3.id, description='Logo Concept Designs (3 options)', quantity=3, unit_price_cents=30000))
        db.add(InvoiceItem(invoice_id=invoice3.id, description='Brand Guide Document', quantity=1, unit_price_cents=90000))

        # Final commit
        db.commit()
        print("Successfully created all invoice items.")
        print("\n✅ Database seeded successfully!")

    except Exception as e:
        print(f"An error occurred: {e}")
        db.rollback() # Rollback changes on error
    finally:
        db.close()

if __name__ == "__main__":
    seed_database()
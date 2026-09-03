# app/models/models.py - FULL CORRECTED VERSION

import uuid
from datetime import datetime

from sqlalchemy import (
    Column,
    String,
    Boolean,
    DateTime,
    ForeignKey,
    Float,
    Integer,
)
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import relationship

from app.core.database import Base

# =============================================================================
# SQLAlchemy Models (Database Tables)
# =============================================================================

class User(Base):
    __tablename__ = "users"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4, index=True)
    email = Column(String, unique=True, index=True, nullable=False)
    username = Column(String, unique=True, index=True, nullable=False)  # ADDED
    full_name = Column(String)
    phone_number = Column(String, nullable=True)
    password_hash = Column(String, nullable=False)
    is_active = Column(Boolean, default=True)
    
    # Profile & Company Details (Optional)
    company_name = Column(String, nullable=True)
    address = Column(String, nullable=True)
    logo_path = Column(String, nullable=True)
    signature_path = Column(String, nullable=True)
    kra_pin = Column(String, nullable=True) # for eTIMS integration
    etims_branch_id = Column(String, nullable=True)
    etims_device_sn = Column(String, nullable=True)
    etims_vscu_key = Column(String, nullable=True)
    
    # Relationship to the invoices this user owns
    invoices = relationship("Invoice", back_populates="owner", cascade="all, delete-orphan")


class Invoice(Base):
    __tablename__ = "invoices"
    
    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4, index=True)
    client_name = Column(String, nullable=False)
    client_email = Column(String, nullable=True)
    client_phone = Column(String, nullable=True)
    client_address = Column(String, nullable=True)
    
    invoice_number = Column(String, nullable=True)
    due_date = Column(DateTime, nullable=True)
    status = Column(String, default="draft")
    
    notes = Column(String, nullable=True)
    currency = Column(String, default="KES")
    
    subtotal = Column(Float, default=0.0)
    tax_rate = Column(Float, default=0.0)
    tax_amount = Column(Float, default=0.0)
    total = Column(Float, default=0.0)
    
    # Business Snapshot
    business_name = Column(String, nullable=True)
    business_email = Column(String, nullable=True)
    business_phone = Column(String, nullable=True)
    business_address = Column(String, nullable=True)
    business_logo_url = Column(String, nullable=True)
    business_signature_url = Column(String, nullable=True)
    business_address_image_url = Column(String, nullable=True)

    created_at = Column(DateTime, default=datetime.utcnow)
    
    # Foreign key to the owner (user)
    owner_id = Column(UUID(as_uuid=True), ForeignKey("users.id"), nullable=False)
    
    # A unique, public ID for sharing links
    public_id = Column(String, unique=True, index=True, nullable=False, default=lambda: str(uuid.uuid4()))
    
    # A flag to control if the invoice is shareable
    is_shared = Column(Boolean, default=False, nullable=False)
    
    # eTIMS Details
    etims_signature = Column(String, nullable=True)
    etims_cu_number = Column(String, nullable=True)
    etims_qr_code = Column(String, nullable=True)
    etims_status = Column(String, default="pending")
    
    # Relationships
    owner = relationship("User", back_populates="invoices")
    items = relationship("InvoiceItem", back_populates="invoice", cascade="all, delete-orphan")


class InvoiceItem(Base):
    __tablename__ = "invoice_items"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4, index=True)
    description = Column(String, nullable=False)
    quantity = Column(Float, nullable=False)
    unit_price = Column(Float, nullable=False)
    
    # Foreign key to the invoice this item belongs to
    invoice_id = Column(UUID(as_uuid=True), ForeignKey("invoices.id"), nullable=False)
    
    # Relationship
    invoice = relationship("Invoice", back_populates="items")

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
    Text,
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
    etims_configuration = relationship(
        "EtimsConfiguration",
        back_populates="owner",
        uselist=False,
        cascade="all, delete-orphan",
    )


class Invoice(Base):
    __tablename__ = "invoices"
    
    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4, index=True)
    client_name = Column(String, nullable=False)
    client_email = Column(String, nullable=True)
    client_phone = Column(String, nullable=True)
    client_address = Column(String, nullable=True)
    # Buyer PIN when the customer is a registered taxpayer. Optional for B2C.
    client_kra_pin = Column(String, nullable=True)
    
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
    etims_submission = relationship(
        "EtimsSubmission",
        back_populates="invoice",
        uselist=False,
        cascade="all, delete-orphan",
    )


class InvoiceItem(Base):
    __tablename__ = "invoice_items"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4, index=True)
    description = Column(String, nullable=False)
    quantity = Column(Float, nullable=False)
    unit_price = Column(Float, nullable=False)
    # Registered KRA product metadata. InvoiceSnap can always issue and share an
    # invoice without these values, but an eTIMS sale is rejected locally until
    # the item code and classification assigned by KRA are present.
    kra_item_code = Column(String, nullable=True)
    kra_item_class_code = Column(String, nullable=True)
    kra_unit_code = Column(String, nullable=True)
    
    # Foreign key to the invoice this item belongs to
    invoice_id = Column(UUID(as_uuid=True), ForeignKey("invoices.id"), nullable=False)
    
    # Relationship
    invoice = relationship("Invoice", back_populates="items")


class EtimsConfiguration(Base):
    """Per-business eTIMS registration and connection settings.

    This table is deliberately separate from the business profile so a KRA
    configuration problem cannot block profile updates or invoice operations.
    """

    __tablename__ = "etims_configurations"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4, index=True)
    owner_id = Column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        unique=True,
        index=True,
    )
    enabled = Column(Boolean, default=False, nullable=False)
    environment = Column(String, default="sandbox", nullable=False)
    integration_method = Column(String, default="OSCU", nullable=False)
    connection_state = Column(String, default="INCOMPLETE", nullable=False)
    kra_pin = Column(String, nullable=True)
    branch_id = Column(String, default="00", nullable=False)
    device_serial = Column(String, nullable=True)

    # Populated from a successful KRA initialization/verification response.
    taxpayer_name = Column(String, nullable=True)
    branch_name = Column(String, nullable=True)
    device_id = Column(String, nullable=True)
    sdc_id = Column(String, nullable=True)
    mrc_no = Column(String, nullable=True)

    # Credentials are Fernet-encrypted. They are never returned by the API.
    cmc_key_encrypted = Column(Text, nullable=True)
    sign_key_encrypted = Column(Text, nullable=True)
    intrl_key_encrypted = Column(Text, nullable=True)

    # Deprecated legacy fields. They remain for data preservation and are no
    # longer used for authentication; KRA OSCU uses cmcKey and VSCU manages its
    # own local keys.
    api_base_url = Column(String, nullable=True)
    api_key = Column(String, nullable=True)
    default_tax_type = Column(String, default="D", nullable=False)
    next_invoice_number = Column(Integer, default=1, nullable=False)
    last_error = Column(Text, nullable=True)
    last_checked_at = Column(DateTime, nullable=True)
    last_verified_at = Column(DateTime, nullable=True)
    created_at = Column(DateTime, default=datetime.utcnow, nullable=False)
    updated_at = Column(
        DateTime,
        default=datetime.utcnow,
        onupdate=datetime.utcnow,
        nullable=False,
    )

    owner = relationship("User", back_populates="etims_configuration")

class EtimsSubmission(Base):
    """Current eTIMS processing state for one InvoiceSnap invoice."""

    __tablename__ = "etims_submissions"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4, index=True)
    invoice_id = Column(
        UUID(as_uuid=True),
        ForeignKey("invoices.id", ondelete="CASCADE"),
        nullable=False,
        unique=True,
        index=True,
    )
    owner_id = Column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    status = Column(String, default="pending", nullable=False)
    trader_invoice_number = Column(String, nullable=True)
    kra_invoice_number = Column(Integer, nullable=True)
    kra_receipt_number = Column(String, nullable=True)
    control_unit_number = Column(String, nullable=True)
    internal_data = Column(Text, nullable=True)
    signature = Column(String, nullable=True)
    qr_code = Column(String, nullable=True)
    attempts = Column(Integer, default=0, nullable=False)
    last_error = Column(Text, nullable=True)
    request_payload = Column(Text, nullable=True)
    response_payload = Column(Text, nullable=True)
    submitted_at = Column(DateTime, nullable=True)
    certified_at = Column(DateTime, nullable=True)
    next_retry_at = Column(DateTime, nullable=True)
    created_at = Column(DateTime, default=datetime.utcnow, nullable=False)
    updated_at = Column(
        DateTime,
        default=datetime.utcnow,
        onupdate=datetime.utcnow,
        nullable=False,
    )

    invoice = relationship("Invoice", back_populates="etims_submission")

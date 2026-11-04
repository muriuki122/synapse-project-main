# app/models/schemas.py
import re

from pydantic import BaseModel, EmailStr, ConfigDict, field_validator
from datetime import datetime
from typing import List, Optional
from uuid import UUID

# --- Base Schemas ---

class UserBase(BaseModel):
    email: EmailStr

class UserRegister(BaseModel):
    name: str
    username: str
    email: EmailStr
    password: str
    phone: str

class UserResponse(UserBase):
    id: UUID
    username: str
    full_name: str
    phone_number: Optional[str] = None
    
    model_config = ConfigDict(from_attributes=True)

class User(UserResponse):
    invoices: List["Invoice"] = []

# --- Invoice Item Schemas ---

class InvoiceItemBase(BaseModel):
    description: str
    quantity: float
    unit_price: float
    kra_item_code: Optional[str] = None
    kra_item_class_code: Optional[str] = None
    kra_unit_code: Optional[str] = None

class InvoiceItemCreate(InvoiceItemBase):
    pass

class InvoiceItem(InvoiceItemBase):
    id: UUID
    invoice_id: UUID
    
    model_config = ConfigDict(from_attributes=True)

# --- Invoice Schemas ---

class InvoiceBase(BaseModel):
    client_name: str
    client_email: Optional[str] = None
    client_phone: Optional[str] = None
    client_address: Optional[str] = None
    client_kra_pin: Optional[str] = None
    
    invoice_number: Optional[str] = None
    due_date: Optional[datetime] = None
    status: Optional[str] = "draft"
    
    notes: Optional[str] = None
    currency: Optional[str] = "KES"
    
    subtotal: float = 0.0
    tax_rate: float = 0.0
    tax_amount: float = 0.0
    total: float = 0.0
    
    business_name: Optional[str] = None
    business_email: Optional[str] = None
    business_phone: Optional[str] = None
    business_address: Optional[str] = None
    business_logo_url: Optional[str] = None
    business_signature_url: Optional[str] = None
    business_address_image_url: Optional[str] = None

    is_shared: bool = False

    @field_validator("client_kra_pin")
    @classmethod
    def _validate_client_kra_pin(cls, value: Optional[str]) -> Optional[str]:
        if value is None:
            return None
        cleaned = re.sub(r"[^A-Za-z0-9]", "", value).upper()
        if not cleaned:
            return None
        if not re.fullmatch(r"[A-Z][0-9]{9}[A-Z]", cleaned):
            raise ValueError("Client KRA PIN must use the format A123456789Z")
        return cleaned

class InvoiceCreate(InvoiceBase):
    items: List[InvoiceItemBase] = []


class EtimsSubmissionResponse(BaseModel):
    id: UUID
    status: str
    trader_invoice_number: Optional[str] = None
    kra_invoice_number: Optional[int] = None
    kra_receipt_number: Optional[str] = None
    control_unit_number: Optional[str] = None
    internal_data: Optional[str] = None
    signature: Optional[str] = None
    qr_code: Optional[str] = None
    attempts: int = 0
    last_error: Optional[str] = None
    submitted_at: Optional[datetime] = None
    certified_at: Optional[datetime] = None
    next_retry_at: Optional[datetime] = None
    created_at: datetime
    updated_at: datetime

    model_config = ConfigDict(from_attributes=True)


class Invoice(InvoiceBase):
    id: UUID
    created_at: datetime
    owner_id: UUID
    public_id: str
    items: List[InvoiceItem] = []
    etims_submission: Optional[EtimsSubmissionResponse] = None

    # Legacy values stay visible for older app versions. New clients should
    # treat etims_submission as the authoritative certification state.
    etims_signature: Optional[str] = None
    etims_cu_number: Optional[str] = None
    etims_qr_code: Optional[str] = None
    etims_status: Optional[str] = None

    model_config = ConfigDict(from_attributes=True)

# --- Token Schemas ---

class Token(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    user_id: str

# Rebuild models to resolve forward references
User.model_rebuild()

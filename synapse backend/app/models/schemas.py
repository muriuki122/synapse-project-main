# app/models/schemas.py
from pydantic import BaseModel, EmailStr, ConfigDict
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

class InvoiceCreate(InvoiceBase):
    items: List[InvoiceItemBase] = []

class Invoice(InvoiceBase):
    id: UUID
    created_at: datetime
    owner_id: UUID
    public_id: str
    items: List[InvoiceItem] = []
    
    model_config = ConfigDict(from_attributes=True)

# --- Token Schemas ---

class Token(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    user_id: str

# Rebuild models to resolve forward references
User.model_rebuild()
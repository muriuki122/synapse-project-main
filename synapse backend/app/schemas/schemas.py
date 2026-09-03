# app/schemas/schemas.py
from datetime import datetime
from typing import List, Optional
from pydantic import BaseModel, EmailStr

# --- User Schemas ---
class UserBase(BaseModel):
    email: EmailStr

class UserCreate(UserBase):
    password: str

class User(UserBase):
    id: str
    is_active: bool
    # We use a forward reference with a string to avoid circular import issues
    invoices: List["Invoice"] = [] 
    
    class Config:
        from_attributes = True

# --- Invoice Item Schemas ---
class InvoiceItemBase(BaseModel):
    description: str
    quantity: int
    unit_price: float

class InvoiceItem(InvoiceItemBase):
    id: str
    invoice_id: str
    
    class Config:
        from_attributes = True

# --- Invoice Schemas ---
class InvoiceBase(BaseModel):
    client_name: str
    is_shared: bool = False

class InvoiceCreate(InvoiceBase):
    # When creating an invoice, you can provide its items
    items: List[InvoiceItemBase] = []

class InvoiceUpdate(BaseModel):
    client_name: Optional[str] = None
    is_shared: Optional[bool] = None
    # You can also update items, e.g., by providing a new list
    items: Optional[List[InvoiceItemBase]] = None

# This is the main schema returned to the client
class Invoice(InvoiceBase):
    id: str
    created_at: datetime
    owner_id: str
    public_id: str
    items: List[InvoiceItem] = []
    
    class Config:
        from_attributes = True

# --- Auth Schemas ---
class Token(BaseModel):
    access_token: str
    token_type: str

# This resolves the forward reference in the User schema
# See: https://pydantic-docs.helpmanual.io/usage/postponed_annotations/
User.model_rebuild()
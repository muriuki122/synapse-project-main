# app/schemas/invoice.py
from pydantic import BaseModel
from typing import List, Optional
from datetime import datetime


class InvoiceItemBase(BaseModel):
    description: str
    quantity: float
    unit_price_cents: int


class InvoiceItemCreate(InvoiceItemBase):
    pass


class InvoiceItemResponse(InvoiceItemBase):
    id: str
    
    class Config:
        from_attributes = True


class InvoiceBase(BaseModel):
    client_name: str
    currency: str
    notes: Optional[str] = ""


class InvoiceCreate(InvoiceBase):
    items: List[InvoiceItemCreate]


class InvoiceResponse(InvoiceBase):
    id: str
    public_id: str
    total_cents: int
    created_at: datetime
    items: Optional[List[InvoiceItemResponse]] = []
    
    # eTIMS Details
    etims_signature: Optional[str] = None
    etims_cu_number: Optional[str] = None
    etims_qr_code: Optional[str] = None
    etims_status: Optional[str] = "pending"
    
    class Config:
        from_attributes = True
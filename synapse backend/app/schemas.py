# synapse backend/app/schemas.py
from pydantic import BaseModel
from datetime import datetime

class InvoiceBase(BaseModel):
    id: str
    client_name: str
    client_email: str | None = None
    # ... add all other fields from your model

class InvoiceCreate(InvoiceBase):
    pass

class Invoice(InvoiceBase):
    id: str
    created_at: datetime
    owner_id: str
    public_id: str

    class Config:
        from_attributes = True # Pydantic V2
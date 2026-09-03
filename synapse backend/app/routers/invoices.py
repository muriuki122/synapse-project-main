# synapse backend/app/routers/invoices.py
from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session
from typing import List
from .. import models, schemas, database

router = APIRouter()

@router.post("/sync", response_model=schemas.Invoice)
def sync_invoice(
    invoice_data: schemas.InvoiceCreate, 
    db: Session = Depends(database.get_db)
    # TODO: Add user authentication dependency here
):
    """
    Receives an invoice from the mobile app.
    Creates it if it's new, or updates it if it already exists.
    """
    db_invoice = db.query(models.Invoice).filter(models.Invoice.id == invoice_data.id).first()
    
    if db_invoice:
        # Update existing invoice
        for key, value in invoice_data.dict().items():
            setattr(db_invoice, key, value)
    else:
        # Create new invoice
        # TODO: Generate a unique public_id here
        db_invoice = models.Invoice(**invoice_data.dict(), public_id="some-unique-id")
        db.add(db_invoice)
    
    db.commit()
    db.refresh(db_invoice)
    return db_invoice

@router.get("/{invoice_id}/public", response_model=schemas.Invoice)
def get_public_invoice(invoice_id: str, db: Session = Depends(database.get_db)):
    """
    Returns an invoice for viewing via a public link.
    """
    invoice = db.query(models.Invoice).filter(models.Invoice.public_id == invoice_id).first()
    if not invoice:
        raise HTTPException(status_code=404, detail="Invoice not found")
    return invoice
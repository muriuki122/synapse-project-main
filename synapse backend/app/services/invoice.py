# app/services/invoice.py
from typing import List, Optional
from sqlalchemy.orm import Session
from fastapi import HTTPException, status

from app.models.models import Invoice, InvoiceItem, User
from app.schemas.invoice import InvoiceCreate, InvoiceResponse
from app.services.public_id import generate_public_id


class InvoiceService:
    @staticmethod
    def create_invoice(db: Session, user_id: str, invoice_data: InvoiceCreate) -> Invoice:
        # Calculate total
        total_cents = sum(
            item.quantity * item.unit_price_cents 
            for item in invoice_data.items
        )
        
        # Create invoice
        db_invoice = Invoice(
            user_id=user_id,
            public_id=generate_public_id(),
            client_name=invoice_data.client_name,
            currency=invoice_data.currency,
            notes=invoice_data.notes,
            total_cents=total_cents
        )
        db.add(db_invoice)
        db.commit()
        db.refresh(db_invoice)
        
        # Create invoice items
        for item_data in invoice_data.items:
            db_item = InvoiceItem(
                invoice_id=db_invoice.id,
                description=item_data.description,
                quantity=item_data.quantity,
                unit_price_cents=item_data.unit_price_cents
            )
            db.add(db_item)
        
        db.commit()
        db.refresh(db_invoice)
        return db_invoice
    
    @staticmethod
    def get_user_invoices(db: Session, user_id: str, limit: int = 200) -> List[Invoice]:
        return db.query(Invoice).filter(
            Invoice.user_id == user_id
        ).order_by(Invoice.created_at.desc()).limit(limit).all()
    
    @staticmethod
    def get_invoice_by_public_id(db: Session, public_id: str) -> Optional[Invoice]:
        return db.query(Invoice).filter(Invoice.public_id == public_id).first()
    
    @staticmethod
    def get_invoice_items(db: Session, invoice_id: str) -> List[InvoiceItem]:
        return db.query(InvoiceItem).filter(InvoiceItem.invoice_id == invoice_id).all()
    
    @staticmethod
    def invoice_to_response(db: Session, invoice: Invoice) -> InvoiceResponse:
        items = InvoiceService.get_invoice_items(db, invoice.id)
        return InvoiceResponse(
            id=str(invoice.id),
            public_id=invoice.public_id,
            client_name=invoice.client_name,
            currency=invoice.currency,
            notes=invoice.notes,
            total_cents=invoice.total_cents,
            created_at=invoice.created_at,
            items=[
                InvoiceItemResponse(
                    id=str(item.id),
                    description=item.description,
                    quantity=item.quantity,
                    unit_price_cents=item.unit_price_cents
                ) for item in items
            ]
        )
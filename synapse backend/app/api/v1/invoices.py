# synapse backend/app/api/v1/invoices.py
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session
from typing import List
import uuid

from app.core.database import get_db
from app.models.schemas import InvoiceCreate, Invoice as InvoiceSchema
from app.models.models import Invoice as InvoiceModel, InvoiceItem as InvoiceItemModel
from app.core.security import get_current_user
from app.models.models import User as UserModel
from app.core.queue import TaskQueue
from app.core.config import settings
from app.services.etims_integration import (
    enqueue_invoice_submission,
    mark_invoice_changed,
)

router = APIRouter(
    prefix="/invoices",
    tags=["invoices"]
)


def _queue_etims_for_issued_invoice(db: Session, invoice: InvoiceModel) -> None:
    """Best-effort background eTIMS queueing after the invoice is committed.

    eTIMS is optional and must never turn a successful invoice save into an
    error. Drafts are not submitted; an issued/sent/paid invoice is eligible.
    """
    if (invoice.status or "").lower() in {"draft", "cancelled"}:
        return
    try:
        enqueue_invoice_submission(db, invoice)
    except Exception as exc:
        # The invoice has already been committed and remains fully usable.
        print(f"eTIMS queueing skipped for invoice {invoice.id}: {exc}")

def _get_owned_invoice(db: Session, invoice_id: str, user_id):
    # The app sends canonical (dashed) UUID strings, while SQLite stores them
    # normalized without dashes. Parsing the id to a UUID object lets
    # SQLAlchemy bind the value in the format the column actually uses.
    try:
        parsed_invoice_id = uuid.UUID(invoice_id)
    except (ValueError, TypeError, AttributeError):
        return None

    return (
        db.query(InvoiceModel)
        .filter(
            InvoiceModel.id == parsed_invoice_id,
            InvoiceModel.owner_id == user_id,
        )
        .first()
    )

@router.post("/", response_model=InvoiceSchema)
def create_invoice(
    invoice: InvoiceCreate, 
    db: Session = Depends(get_db),
    current_user: UserModel = Depends(get_current_user)
):
    new_invoice_data = invoice.dict()
    items_data = new_invoice_data.pop('items', []) # Extract items

    new_invoice_data['owner_id'] = current_user.id
    new_invoice_data['public_id'] = str(uuid.uuid4())

    db_invoice = InvoiceModel(**new_invoice_data)
    
    # Manually create InvoiceItem instances
    for item_data in items_data:
        db_item = InvoiceItemModel(**item_data)
        db_invoice.items.append(db_item)

    db.add(db_invoice)
    db.commit()
    db.refresh(db_invoice)
    _queue_etims_for_issued_invoice(db, db_invoice)
    db.refresh(db_invoice)
    return db_invoice

@router.get("/", response_model=List[InvoiceSchema])
def read_invoices(
    skip: int = 0, 
    limit: int = 100, 
    db: Session = Depends(get_db),
    current_user: UserModel = Depends(get_current_user)
):
    invoices = (
        db.query(InvoiceModel)
        .filter(InvoiceModel.owner_id == current_user.id)
        .order_by(InvoiceModel.created_at.desc())
        .offset(skip)
        .limit(limit)
        .all()
    )
    return invoices

@router.get("/{invoice_id}", response_model=InvoiceSchema)
def read_invoice(invoice_id: str, db: Session = Depends(get_db), current_user: UserModel = Depends(get_current_user)):
    db_invoice = _get_owned_invoice(db, invoice_id, current_user.id)
    if not db_invoice:
        raise HTTPException(status_code=404, detail="Invoice not found")
    return db_invoice

@router.put("/{invoice_id}", response_model=InvoiceSchema)
def update_invoice(
    invoice_id: str,
    invoice_update: InvoiceCreate, # Reusing InvoiceCreate or a proper Update schema
    db: Session = Depends(get_db),
    current_user: UserModel = Depends(get_current_user)
):
    db_invoice = _get_owned_invoice(db, invoice_id, current_user.id)
    if not db_invoice:
        raise HTTPException(status_code=404, detail="Invoice not found")
    
    update_data = invoice_update.dict(exclude_unset=True)
    items_data = update_data.pop('items', None)

    was_sent_to_etims = bool(
        db_invoice.etims_submission
        and db_invoice.etims_submission.status in {"certified", "submitted"}
    )
    for key, value in update_data.items():
        setattr(db_invoice, key, value)
    
    if items_data is not None:
        # Simple approach: clear and recreate items
        # In production, you'd want a more sophisticated diffing approach
        db.query(InvoiceItemModel).filter(
            InvoiceItemModel.invoice_id == db_invoice.id
        ).delete()
        for item_data in items_data:
            db_item = InvoiceItemModel(**item_data)
            db_invoice.items.append(db_item)

    if was_sent_to_etims:
        mark_invoice_changed(db, db_invoice)
    db.commit()
    db.refresh(db_invoice)
    if not was_sent_to_etims:
        _queue_etims_for_issued_invoice(db, db_invoice)
        db.refresh(db_invoice)
    return db_invoice

@router.put("/{invoice_id}/share", response_model=InvoiceSchema)
def toggle_invoice_sharing(
    invoice_id: str,
    is_shared: bool,
    db: Session = Depends(get_db),
    current_user: UserModel = Depends(get_current_user)
):
    db_invoice = _get_owned_invoice(db, invoice_id, current_user.id)
    if not db_invoice:
        raise HTTPException(status_code=404, detail="Invoice not found")
    
    db_invoice.is_shared = is_shared
    db.commit()
    db.refresh(db_invoice)
    return db_invoice

@router.get("/public/{public_id}", response_model=InvoiceSchema, include_in_schema=False)
def get_public_invoice(public_id: str, db: Session = Depends(get_db)):
    invoice = db.query(InvoiceModel).filter(
        InvoiceModel.public_id == public_id,
        InvoiceModel.is_shared == True
    ).first()
    if not invoice:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Invoice not found or link is disabled")
    return invoice

@router.post("/{invoice_id}/send-email")
async def send_invoice_email(
    invoice_id: str,
    db: Session = Depends(get_db),
    current_user: UserModel = Depends(get_current_user)
):
    """
    Trigger a background task to send the invoice via email.
    """
    db_invoice = _get_owned_invoice(db, invoice_id, current_user.id)
    
    if not db_invoice:
        raise HTTPException(status_code=404, detail="Invoice not found")
    
    if not db_invoice.client_email:
        raise HTTPException(status_code=400, detail="Client email is not set for this invoice")

    # Initialize the TaskQueue
    queue = TaskQueue(settings.queue_db_url)
    
    # Prepare the payload for the worker
    # The worker.py expects a specific format for 'send_invoice' task
    payload = {
        "invoice_id": db_invoice.id,
        "client_name": db_invoice.client_name,
        "customer_email": db_invoice.client_email,
        "total_cents": db_invoice.total_cents,
        "currency": db_invoice.currency,
        "notes": db_invoice.notes,
        "user_id": current_user.id,
        "items": [
            {
                "description": item.description,
                "quantity": item.quantity,
                "unit_price_cents": item.unit_price_cents
            } for item in db_invoice.items
        ]
    }
    
    # Add to queue
    queue.add_task("send_invoice", payload)
    
    return {"message": f"Email task for invoice {invoice_id} has been queued."}

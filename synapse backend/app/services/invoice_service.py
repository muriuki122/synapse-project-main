# app/services/invoice_service.py
import os
import aiosmtplib
from email.message import EmailMessage
import logging
import io
from uuid import uuid4

# ReportLab imports
from reportlab.platypus import SimpleDocTemplate, Table, TableStyle, Paragraph
from reportlab.lib.styles import getSampleStyleSheet
from reportlab.lib.pagesizes import letter
from reportlab.lib import colors

# SQLAlchemy imports
from sqlalchemy.orm import Session

from app.core.config import settings
from app.models.models import InvoiceInDB, InvoiceItemInDB
from app.core.database import SessionLocal

# Setup logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

async def generate_pdf_invoice(invoice_data: dict) -> bytes:
    """Generates a PDF from invoice data using ReportLab."""
    
    # Calculate total from cents to dollars for display
    total_dollars = invoice_data['total_cents'] / 100
    
    # Create a buffer to store the PDF in memory
    buffer = io.BytesIO()
    doc = SimpleDocTemplate(buffer, pagesize=letter)

    elements = []
    styles = getSampleStyleSheet()

    elements.append(Paragraph(f"Invoice for {invoice_data['client_name']}", styles['h1']))
    elements.append(Paragraph(f"Public ID: {invoice_data['public_id']}", styles['Normal']))
    elements.append(Paragraph(f"Currency: {invoice_data['currency']}", styles['Normal']))
    if invoice_data.get('notes'):
        elements.append(Paragraph(f"Notes: {invoice_data['notes']}", styles['Normal']))
    elements.append(Paragraph("<br/>", styles['Normal']))

    # Create table data
    table_data = [['Description', 'Quantity', 'Unit Price', 'Total']]
    for item in invoice_data['items']:
        unit_price_dollars = item['unit_price_cents'] / 100
        total_item_dollars = (item['unit_price_cents'] * item['quantity']) / 100
        table_data.append([
            item['description'],
            str(item['quantity']),
            f"${unit_price_dollars:.2f}",
            f"${total_item_dollars:.2f}"
        ])
    table_data.append(['', '', 'Total:', f"${total_dollars:.2f}"])

    table = Table(table_data)
    style = TableStyle([
        ('BACKGROUND', (0, 0), (-1, 0), colors.grey),
        ('TEXTCOLOR', (0, 0), (-1, 0), colors.whitesmoke),
        ('ALIGN', (0, 0), (-1, -1), 'CENTER'),
        ('FONTNAME', (0, 0), (-1, 0), 'Helvetica-Bold'),
        ('FONTSIZE', (0, 0), (-1, 0), 14),
        ('BOTTOMPADDING', (0, 0), (-1, 0), 12),
        ('BACKGROUND', (0, 1), (-1, -2), colors.beige),
        ('BACKGROUND', (-1, -1), (-1, -1), colors.grey),
        ('FONTNAME', (-1, -1), (-1, -1), 'Helvetica-Bold'),
        ('GRID', (0, 0), (-1, -1), 1, colors.black)
    ])
    table.setStyle(style)
    elements.append(table)

    doc.build(elements)
    pdf_content = buffer.getvalue()
    buffer.close()
    return pdf_content

def save_invoice_to_db(invoice_data: dict, status: str = "pending") -> str:
    """Saves the invoice and its items to the database."""
    db = SessionLocal()
    try:
        # Calculate total in cents
        total_cents = sum(item['unit_price_cents'] * item['quantity'] for item in invoice_data['items'])
        
        # Create the main invoice record
        db_invoice = InvoiceInDB(
            user_id=invoice_data['user_id'],
            public_id=str(uuid4()).replace('-', '')[:8], # Generate a short public ID
            client_name=invoice_data['client_name'],
            currency=invoice_data.get('currency', 'USD'),
            notes=invoice_data.get('notes'),
            total_cents=total_cents,
            status=status
        )
        db.add(db_invoice)
        db.flush() # Get the ID of the new invoice without committing

        # Create the item records
        for item_data in invoice_data['items']:
            db_item = InvoiceItemInDB(
                invoice_id=db_invoice.id,
                description=item_data['description'],
                quantity=item_data['quantity'],
                unit_price_cents=item_data['unit_price_cents']
            )
            db.add(db_item)
        
        db.commit()
        return db_invoice.id
    finally:
        db.close()

# The send_email function remains the same, just needs to be passed the correct ID
async def send_email_with_invoice(to_email: str, subject: str, pdf_content: bytes, invoice_id: str):
    """Sends an email with the PDF invoice attached."""
    message = EmailMessage()
    message["From"] = settings.smtp_user
    message["To"] = to_email
    message["Subject"] = subject
    message.set_content(f"Please find your invoice #{invoice_id} attached.")

    message.add_attachment(
        pdf_content,
        maintype="application",
        subtype="pdf",
        filename=f"invoice_{invoice_id}.pdf"
    )

    await aiosmtplib.send(
        message,
        hostname=settings.smtp_server,
        port=settings.smtp_port,
        start_tls=True,
        username=settings.smtp_user,
        password=settings.smtp_password,
    )
    logger.info(f"Successfully sent email to {to_email}")
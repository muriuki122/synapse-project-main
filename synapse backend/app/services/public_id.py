# app/services/public_id.py
import secrets
import base64


def generate_public_id() -> str:
    """Generate a random public ID for invoices"""
    token_bytes = secrets.token_bytes(18)
    return base64.urlsafe_b64encode(token_bytes).decode('utf-8').rstrip('=')
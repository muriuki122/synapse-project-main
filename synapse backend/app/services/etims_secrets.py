"""Encryption helpers for eTIMS device credentials stored at rest."""

from __future__ import annotations

import base64
import hashlib
import logging
from typing import Any, Optional

from cryptography.fernet import Fernet, InvalidToken

from app.core.config import settings

logger = logging.getLogger(__name__)

# Field names that must never be stored in request/response audit payloads.
SENSITIVE_KEY_PARTS = (
    "cmc",
    "sign",
    "intrl",
    "secret",
    "token",
    "password",
    "api_key",
    "apikey",
)


def _fernet() -> Fernet:
    material = (settings.etims_encryption_key or "").strip()
    if not material:
        # Existing deployments only have SECRET_KEY. Deriving a separate key
        # with a domain label keeps eTIMS ciphertext isolated from JWT signing.
        material = f"{settings.secret_key}:invoiceSnap:etims:v1"
    digest = hashlib.sha256(material.encode("utf-8")).digest()
    return Fernet(base64.urlsafe_b64encode(digest))


def encrypt_secret(value: Optional[str]) -> Optional[str]:
    """Encrypt a credential for storage. Empty values stay empty."""
    if value is None:
        return None
    cleaned = str(value).strip()
    if not cleaned:
        return None
    return _fernet().encrypt(cleaned.encode("utf-8")).decode("ascii")


def decrypt_secret(value: Optional[str]) -> Optional[str]:
    """Decrypt a stored credential without leaking it through logs."""
    if not value:
        return None
    try:
        return _fernet().decrypt(str(value).encode("ascii")).decode("utf-8")
    except (InvalidToken, ValueError, TypeError):
        logger.warning("Stored eTIMS credential could not be decrypted")
        return None


def secret_is_stored(value: Optional[str]) -> bool:
    return bool(value)


def _is_sensitive_key(key: Any) -> bool:
    lowered = str(key).lower().replace("_", "").replace("-", "")
    return any(part.replace("_", "") in lowered for part in SENSITIVE_KEY_PARTS)


def redact_secrets(value: Any) -> Any:
    """Return a log/audit-safe copy of a KRA request or response payload."""
    if isinstance(value, dict):
        redacted = {}
        for key, item in value.items():
            if _is_sensitive_key(key):
                redacted[key] = "***REDACTED***" if item not in (None, "") else None
            else:
                redacted[key] = redact_secrets(item)
        return redacted
    if isinstance(value, list):
        return [redact_secrets(item) for item in value]
    return value

from datetime import datetime
from typing import Dict, Optional
from uuid import UUID

from pydantic import BaseModel, ConfigDict, field_validator


class EtimsConfigurationUpdate(BaseModel):
    enabled: bool = False
    environment: str = "sandbox"
    integration_method: str = "OSCU"
    kra_pin: Optional[str] = None
    branch_id: str = "00"
    device_serial: Optional[str] = None
    taxpayer_name: Optional[str] = None
    api_base_url: Optional[str] = None
    default_tax_type: str = "D"
    clear_credentials: bool = False

    @field_validator("environment")
    @classmethod
    def _normalise_environment(cls, value: str) -> str:
        cleaned = (value or "sandbox").strip().lower()
        if cleaned not in {"sandbox", "production"}:
            raise ValueError("environment must be sandbox or production")
        return cleaned

    @field_validator("integration_method")
    @classmethod
    def _normalise_method(cls, value: str) -> str:
        cleaned = (value or "OSCU").strip().upper()
        if cleaned not in {"OSCU", "VSCU"}:
            raise ValueError("integration_method must be OSCU or VSCU")
        return cleaned

    @field_validator("kra_pin")
    @classmethod
    def _normalise_pin(cls, value: Optional[str]) -> Optional[str]:
        if value is None:
            return None
        cleaned = "".join(ch for ch in value.upper() if ch.isalnum())
        return cleaned or None

    @field_validator("branch_id")
    @classmethod
    def _normalise_branch(cls, value: str) -> str:
        cleaned = (value or "00").strip()
        if not cleaned:
            return "00"
        if len(cleaned) != 2 or not cleaned.isdigit():
            raise ValueError("branch_id must be exactly two digits")
        return cleaned

    @field_validator("device_serial", "api_base_url", "taxpayer_name")
    @classmethod
    def _clean_optional(cls, value: Optional[str]) -> Optional[str]:
        if value is None:
            return None
        cleaned = value.strip()
        return cleaned or None

    @field_validator("default_tax_type")
    @classmethod
    def _normalise_tax_type(cls, value: str) -> str:
        cleaned = (value or "D").strip().upper()[:1]
        if cleaned not in {"A", "B", "C", "D", "E"}:
            raise ValueError("default_tax_type must be A, B, C, D or E")
        return cleaned


class EtimsConfigurationResponse(BaseModel):
    id: Optional[UUID] = None
    owner_id: UUID
    enabled: bool = False
    environment: str = "sandbox"
    integration_method: str = "OSCU"
    connection_state: str = "INCOMPLETE"
    kra_pin: Optional[str] = None
    branch_id: str = "00"
    device_serial: Optional[str] = None
    taxpayer_name: Optional[str] = None
    branch_name: Optional[str] = None
    device_id: Optional[str] = None
    sdc_id: Optional[str] = None
    mrc_no: Optional[str] = None
    api_base_url: Optional[str] = None
    has_cmc_key: bool = False
    has_sign_key: bool = False
    has_intrl_key: bool = False
    default_tax_type: str = "D"
    next_invoice_number: int = 1
    ready: bool = False
    last_error: Optional[str] = None
    last_checked_at: Optional[datetime] = None
    last_verified_at: Optional[datetime] = None
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None

    model_config = ConfigDict(from_attributes=True)


class EtimsScanExtractRequest(BaseModel):
    text: str
    source: str = "camera"

    @field_validator("text")
    @classmethod
    def _validate_text(cls, value: str) -> str:
        cleaned = (value or "").strip()
        if not cleaned:
            raise ValueError("Scanned text is empty")
        if len(cleaned) > 20000:
            raise ValueError("Scanned text is too large")
        return cleaned


class EtimsScanExtractResponse(BaseModel):
    fields: Dict[str, str] = {}
    warnings: list[str] = []
    invoice_qr_detected: bool = False
    detected_format: str = "text"


class EtimsVerificationResponse(BaseModel):
    success: bool
    state: str
    message: str
    configuration: EtimsConfigurationResponse

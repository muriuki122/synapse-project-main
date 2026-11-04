"""Extraction of eTIMS onboarding details from scanned QR/text.

KRA does not publish a registration QR that authorizes a third-party system.
This parser therefore treats all input as untrusted text, extracts only fields
that are visibly present, and leaves everything else for manual review.
"""

from __future__ import annotations

import json
import base64
import re
from typing import Any, Dict, Iterable, List, Optional, Tuple
from urllib.parse import parse_qs, urlparse

from app.services.etims import PIN_PATTERN, normalise_pin
from app.core.config import settings

_FIELD_ALIASES: Dict[str, Tuple[str, ...]] = {
    "kra_pin": (
        "tin",
        "krapin",
        "krapinnumber",
        "taxpayerpin",
        "taxpin",
        "pin",
    ),
    "branch_id": (
        "bhfid",
        "bhfld",
        "bhf",
        "branchid",
        "branchno",
        "branch",
    ),
    "device_serial": (
        "dvcsrlno",
        "deviceserial",
        "deviceserialnumber",
        "deviceserialno",
        "devicesnnumber",
        "devicesn",
        "serialnumber",
        "serialno",
        "deviceno",
    ),
    "taxpayer_name": (
        "taxprnm",
        "taxpayername",
        "businessname",
        "tradename",
        "tradername",
        "companyname",
        "name",
    ),
    "sdc_id": ("sdcid", "sdicid", "controlunitnumber", "cuno"),
    "device_id": ("dvcid", "deviceid"),
    "mrc_no": ("mrcno", "mrcnumber"),
}

_KEY_TO_FIELD: Dict[str, str] = {
    re.sub(r"[^a-z0-9]", "", alias): field
    for field, aliases in _FIELD_ALIASES.items()
    for alias in aliases
}

_LABEL_VALUE = re.compile(
    r"^\s*([A-Za-z][A-Za-z0-9 ._/\-]{1,48})\s*[:=\u2013\u2014-]\s*(.+?)\s*$"
)
_INVOICE_QR = re.compile(
    r"^(\d{8})#(\d{6})#([^#\s]+)#([^#\s]+)#([^#\s]+)#([^#\s]+)$"
)
_PIN_SEARCH = re.compile(PIN_PATTERN, re.IGNORECASE)
_BRANCH_SEARCH = re.compile(r"\b(?:branch(?:\s*id)?|bhf\s*id)\s*[:#-]?\s*(\d{2})\b", re.IGNORECASE)
_SERIAL_SEARCH = re.compile(
    r"\b(?:device\s*(?:serial|sn)|dvc\s*serial|serial\s*(?:no|number))"
    r"\s*[:#-]?\s*([A-Za-z0-9._:-]{2,100})\b",
    re.IGNORECASE,
)


def _canonical_key(value: str) -> str:
    return re.sub(r"[^a-z0-9]", "", value.lower())


def _clean_value(value: Any) -> Optional[str]:
    if value is None:
        return None
    cleaned = str(value).strip().strip("\"'").strip()
    if not cleaned or cleaned.lower() in {"null", "none", "n/a", "na", "-"}:
        return None
    return cleaned


def _flatten_json(value: Any, output: Dict[str, Any]) -> None:
    if isinstance(value, dict):
        for key, item in value.items():
            if isinstance(item, (dict, list)):
                _flatten_json(item, output)
            else:
                output[str(key)] = item
    elif isinstance(value, list):
        for item in value:
            _flatten_json(item, output)


def _looks_like_invoice_qr(text: str) -> bool:
    compact = text.strip()
    if _INVOICE_QR.match(compact):
        return True
    # KRA inspection links commonly carry the same six receipt values as query
    # parameters. They are clearly invoice references, not device onboarding.
    if "://" in compact:
        keys = {key.lower() for key in parse_qs(urlparse(compact).query)}
        if {"cu", "rcpt", "intrl", "sign"} & keys and "tin" not in keys:
            return True
    return False


def _add_field(
    fields: Dict[str, str],
    field: str,
    raw_value: Any,
    warnings: List[str],
) -> None:
    value = _clean_value(raw_value)
    if not value:
        return
    if field == "kra_pin":
        normalised = normalise_pin(value)
        if re.fullmatch(PIN_PATTERN, normalised, re.IGNORECASE):
            fields[field] = normalised
        else:
            warnings.append("A KRA PIN was found but is not in the expected format; enter it manually.")
        return
    if field == "branch_id":
        digits = re.sub(r"\D", "", value)
        if len(digits) == 2:
            fields[field] = digits
        else:
            warnings.append("The branch ID was not two digits; enter it manually.")
        return
    if field == "device_serial":
        cleaned = value.strip()
        if 2 <= len(cleaned) <= 100 and re.fullmatch(r"[A-Za-z0-9._:-]+", cleaned):
            fields[field] = cleaned
        else:
            warnings.append("The device serial contains unsupported characters; enter it manually.")
        return
    if field == "sdc_id":
        if re.fullmatch(r"[A-Za-z0-9._:-]{1,64}", value):
            fields[field] = value
        return
    if field == "device_id":
        if re.fullmatch(r"[A-Za-z0-9._:-]{1,64}", value):
            fields[field] = value
        return
    if field == "mrc_no":
        if re.fullmatch(r"[A-Za-z0-9._:-]{1,64}", value):
            fields[field] = value
        return
    if field == "taxpayer_name":
        fields[field] = value[:120]


def _parse_key_values(text: str, fields: Dict[str, str], warnings: List[str]) -> bool:
    found = False
    lines = [line.strip() for line in re.split(r"[\r\n]+", text) if line.strip()]
    for index, line in enumerate(lines):
        match = _LABEL_VALUE.match(line)
        if not match:
            key = _KEY_TO_FIELD.get(_canonical_key(line.rstrip(":")))
            if key and index + 1 < len(lines):
                next_line = lines[index + 1]
                if not _LABEL_VALUE.match(next_line):
                    _add_field(fields, key, next_line, warnings)
                    found = True
            continue
        key = _KEY_TO_FIELD.get(_canonical_key(match.group(1)))
        if key:
            _add_field(fields, key, match.group(2), warnings)
            found = True
    return found


def _parse_json(text: str, fields: Dict[str, str], warnings: List[str]) -> bool:
    try:
        data = json.loads(text)
    except (json.JSONDecodeError, TypeError, ValueError):
        return False
    flattened: Dict[str, Any] = {}
    _flatten_json(data, flattened)
    for key, value in flattened.items():
        field = _KEY_TO_FIELD.get(_canonical_key(key))
        if field:
            _add_field(fields, field, value, warnings)
    return True


def _parse_url(text: str, fields: Dict[str, str], warnings: List[str]) -> bool:
    if "?" not in text:
        return False
    try:
        query = parse_qs(urlparse(text).query)
    except ValueError:
        return False
    if not query:
        return False
    for key, values in query.items():
        field = _KEY_TO_FIELD.get(_canonical_key(key))
        if field and values:
            _add_field(fields, field, values[0], warnings)
    return True


def extract_etims_details(text: str) -> Dict[str, Any]:
    """Extract safe, reviewable fields from arbitrary scanned text."""

    cleaned = (text or "").strip()
    fields: Dict[str, str] = {}
    warnings: List[str] = []
    if not cleaned:
        return {
            "fields": fields,
            "warnings": ["No text was found in the scan."],
            "invoice_qr_detected": False,
            "detected_format": "empty",
        }

    invoice_qr = _looks_like_invoice_qr(cleaned)
    if invoice_qr:
        return {
            "fields": fields,
            "warnings": [
                "This appears to be a KRA invoice verification QR code. It "
                "does not contain eTIMS device registration details. Enter the "
                "branch and device serial manually."
            ],
            "invoice_qr_detected": True,
            "detected_format": "kra_invoice_qr",
        }

    detected_format = "text"
    if _parse_json(cleaned, fields, warnings):
        detected_format = "json"
    else:
        _parse_url(cleaned, fields, warnings)
        _parse_key_values(cleaned, fields, warnings)

    # Fall back to unmistakable values embedded in OCR output. Only the PIN has
    # a sufficiently distinctive official format for a global search.
    if "kra_pin" not in fields:
        pin_match = _PIN_SEARCH.search(cleaned)
        if pin_match:
            _add_field(fields, "kra_pin", pin_match.group(0), warnings)
    if "branch_id" not in fields:
        branch_match = _BRANCH_SEARCH.search(cleaned)
        if branch_match:
            _add_field(fields, "branch_id", branch_match.group(1), warnings)
    if "device_serial" not in fields:
        serial_match = _SERIAL_SEARCH.search(cleaned)
        if serial_match:
            _add_field(fields, "device_serial", serial_match.group(1), warnings)

    expected = ("kra_pin", "branch_id", "device_serial")
    missing = [field for field in expected if field not in fields]
    if missing:
        friendly = {
            "kra_pin": "KRA PIN",
            "branch_id": "branch ID",
            "device_serial": "device serial number",
        }
        warnings.append(
            "Not found in the scan: "
            + ", ".join(friendly[field] for field in missing)
            + ". Complete these fields manually."
        )
    if not fields:
        warnings.append(
            "No supported eTIMS fields were recognised. Use manual entry or upload a clearer document."
        )

    # Preserve warning order while removing duplicates.
    warnings = list(dict.fromkeys(warnings))
    return {
        "fields": fields,
        "warnings": warnings,
        "invoice_qr_detected": False,
        "detected_format": detected_format,
    }


def validate_extracted_fields(fields: Dict[str, Any]) -> Dict[str, str]:
    """Server-side validation used when a scan response is saved."""
    validated: Dict[str, str] = {}
    warnings: List[str] = []
    for field in _FIELD_ALIASES:
        if field in fields:
            _add_field(validated, field, fields[field], warnings)
    if warnings:
        raise ValueError(" ".join(dict.fromkeys(warnings)))
    return validated


class DocumentExtractionUnavailable(Exception):
    """Raised when the deployment has no OCR provider for a document type."""


def extract_text_from_pdf(data: bytes) -> str:
    try:
        from pypdf import PdfReader
    except ImportError as exc:
        raise DocumentExtractionUnavailable(
            "PDF extraction is not installed on this server. Upload an image instead."
        ) from exc
    import io

    try:
        reader = PdfReader(io.BytesIO(data))
        text = "\n".join((page.extract_text() or "") for page in reader.pages)
    except Exception as exc:
        raise ValueError(f"Could not read this PDF: {exc}") from exc
    cleaned = text.strip()
    if not cleaned:
        raise ValueError(
            "This PDF has no selectable text. Upload a clear image of the document instead."
        )
    return cleaned[:20000]


async def transcribe_image_with_vision(data: bytes, mime_type: str) -> str:
    """Optional server-side OCR fallback for platforms without ML Kit.

    Mobile builds use on-device ML Kit. Web/server uploads can use the existing
    OpenAI configuration when present; credentials never reach the client.
    """
    if not settings.openai_api_key:
        raise DocumentExtractionUnavailable(
            "Image OCR on web is not configured. Scan a QR code, enter details "
            "manually, or use the Android/iOS app for on-device OCR."
        )
    from openai import OpenAI

    client = OpenAI(
        api_key=settings.openai_api_key,
        base_url=settings.openai_base_url or "https://api.openai.com/v1",
    )
    encoded = base64.b64encode(data).decode("ascii")
    try:
        completion = client.chat.completions.create(
            model=settings.openai_model,
            messages=[
                {
                    "role": "system",
                    "content": "You transcribe documents exactly. Do not invent text.",
                },
                {
                    "role": "user",
                    "content": [
                        {
                            "type": "text",
                            "text": (
                                "Transcribe every visible line of this eTIMS or "
                                "tax document. Preserve labels, PINs and serial numbers."
                            ),
                        },
                        {
                            "type": "image_url",
                            "image_url": {"url": f"data:{mime_type};base64,{encoded}"},
                        },
                    ],
                },
            ],
            temperature=0,
            max_tokens=2000,
        )
    except Exception as exc:
        raise ValueError(f"Image OCR failed: {exc}") from exc
    return (completion.choices[0].message.content or "").strip()[:20000]

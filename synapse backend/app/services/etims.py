"""KRA eTIMS protocol adapters for OSCU and VSCU.

OSCU is KRA's directly-hosted API. VSCU is a locally installed KRA application
with its own loopback/LAN endpoint. Their paths and authentication are not
interchangeable. These adapters are only called by the verification endpoint
and the background eTIMS worker, never by ordinary invoice requests.
"""

from __future__ import annotations

import ipaddress
import json
import re
import socket
from datetime import datetime, timedelta, timezone
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP
from typing import Any, Dict, Iterable, Optional
from urllib.parse import urlparse

import httpx

from app.core.config import settings
from app.services.etims_secrets import decrypt_secret, redact_secrets

PIN_PATTERN = r"^[A-Z][0-9]{9}[A-Z]$"
BRANCH_PATTERN = r"^[0-9]{2}$"
DEVICE_SERIAL_PATTERN = r"^[A-Za-z0-9._:-]{2,100}$"
ITEM_CODE_PATTERN = r"^[A-Za-z0-9._:-]{1,20}$"
ITEM_CLASS_PATTERN = r"^[0-9]{8,10}$"
UNIT_CODE_PATTERN = r"^[A-Za-z0-9]{1,5}$"
# Kenya has observed UTC+03:00 continuously since 1942 and has no daylight
# saving. A fixed offset avoids requiring the optional tzdata package on
# Windows while still converting InvoiceSnap's UTC timestamps correctly.
KRA_TIMEZONE = timezone(timedelta(hours=3))
MONEY_STEP = Decimal("0.01")

OSCU_SANDBOX_URL = "https://etims-api-sbx.kra.go.ke/etims-api"
OSCU_PRODUCTION_URL = "https://etims-api.kra.go.ke/etims-api"
OSCU_ALLOWED_HOSTS = {"etims-api-sbx.kra.go.ke", "etims-api.kra.go.ke"}
OSCU_INIT_PATH = "/selectInitOsdcInfo"
OSCU_BRANCH_PATH = "/selectBhfList"
OSCU_SALES_PATH = "/saveTrnsSalesOsdc"

VSCU_INIT_PATH = "/initializer/selectInitInfo"
VSCU_SALES_PATH = "/trnsSales/saveSales"

TAX_TYPE_RATES: Dict[str, Optional[float]] = {
    "A": None,  # exempt
    "B": 16.0,
    "C": 0.0,  # zero-rated
    "D": None,  # non-VAT
    "E": 8.0,
}
ALLOWED_TAX_TYPES = set(TAX_TYPE_RATES)


class EtimsError(Exception):
    """Base class for a failed eTIMS operation."""


class EtimsValidationError(EtimsError):
    """The local data cannot produce a valid KRA request."""


class EtimsRejectedError(EtimsError):
    """KRA accepted the HTTP request but rejected the operation."""


class EtimsTransportError(EtimsError):
    """The KRA/VSCU endpoint could not be reached or returned invalid data."""


def normalise_integration_method(value: Any) -> str:
    method = str(value or "OSCU").strip().upper()
    if method not in {"OSCU", "VSCU"}:
        raise EtimsValidationError("Integration method must be OSCU or VSCU.")
    return method


def normalise_pin(value: Any) -> str:
    return re.sub(r"[^A-Za-z0-9]", "", str(value or "")).upper()


def validate_kra_pin(value: Any, *, required: bool = False) -> Optional[str]:
    pin = normalise_pin(value)
    if not pin:
        if required:
            raise EtimsValidationError("A valid KRA PIN is required.")
        return None
    if len(pin) != 11 or not re.fullmatch(PIN_PATTERN, pin):
        raise EtimsValidationError(
            "KRA PIN must use the format A123456789Z (11 characters)."
        )
    return pin


def validate_branch_id(value: Any, *, required: bool = False) -> Optional[str]:
    branch = re.sub(r"\s", "", str(value or ""))
    if not branch:
        if required:
            raise EtimsValidationError("A two-digit eTIMS branch ID is required.")
        return None
    if not re.fullmatch(BRANCH_PATTERN, branch):
        raise EtimsValidationError(
            "eTIMS branch ID must be exactly two digits (for example 00)."
        )
    return branch


def validate_device_serial(value: Any, *, required: bool = False) -> Optional[str]:
    serial = str(value or "").strip()
    if not serial:
        if required:
            raise EtimsValidationError("The eTIMS device serial number is required.")
        return None
    if not re.fullmatch(DEVICE_SERIAL_PATTERN, serial):
        raise EtimsValidationError(
            "Device serial must be 2-100 letters, digits, dots, colons, underscores or hyphens."
        )
    return serial


def validate_default_tax_type(value: Any) -> str:
    code = str(value or "D").strip().upper()[:1]
    if code not in ALLOWED_TAX_TYPES:
        raise EtimsValidationError("Tax type must be one of A, B, C, D or E.")
    return code


def _canonical_oscu_url(environment: str) -> str:
    production = str(environment or "sandbox").strip().lower() == "production"
    configured = (
        settings.etims_oscu_production_base_url
        if production
        else settings.etims_oscu_sandbox_base_url
    ).strip().rstrip("/")
    parsed = urlparse(configured)
    expected_host = "etims-api.kra.go.ke" if production else "etims-api-sbx.kra.go.ke"
    if (
        parsed.scheme != "https"
        or parsed.hostname not in OSCU_ALLOWED_HOSTS
        or parsed.hostname != expected_host
        or parsed.path.rstrip("/") != "/etims-api"
        or parsed.username
        or parsed.password
        or parsed.port not in (None, 443)
    ):
        # Fail closed rather than sending taxpayer data to an unapproved host.
        return OSCU_PRODUCTION_URL if production else OSCU_SANDBOX_URL
    return configured


def _is_private_vscu_address(hostname: str) -> bool:
    try:
        address = ipaddress.ip_address(hostname)
    except ValueError:
        return False
    if address.version == 6 and address.ipv4_mapped:
        address = address.ipv4_mapped
    allowed = address.is_loopback or address.is_private
    blocked = (
        address.is_unspecified
        or address.is_multicast
        or address.is_reserved
        or address.is_link_local
    )
    return bool(allowed and not blocked)


def _resolve_private_vscu_host(hostname: str, port: Optional[int]) -> None:
    """Reject public hostnames, unresolved names and DNS-based SSRF targets."""

    host = (hostname or "").strip().lower().rstrip(".")
    if not host:
        raise EtimsValidationError("VSCU endpoint must include a host.")
    try:
        ipaddress.ip_address(host)
        literals = [host]
    except ValueError:
        try:
            results = socket.getaddrinfo(
                host,
                port or 80,
                type=socket.SOCK_STREAM,
            )
        except OSError as exc:
            raise EtimsValidationError(
                "VSCU host could not be resolved on this network."
            ) from exc
        literals = sorted(
            {str(result[4][0]).split("%", 1)[0] for result in results if result[4]}
        )
        if not literals:
            raise EtimsValidationError(
                "VSCU host could not be resolved on this network."
            )
    if any(not _is_private_vscu_address(address) for address in literals):
        raise EtimsValidationError(
            "VSCU endpoint must resolve only to localhost or a private/LAN address. Public URLs are blocked."
        )


def _validate_vscu_base_url(value: Any, *, resolve_host: bool) -> str:
    url = str(value or settings.etims_vscu_default_base_url).strip().rstrip("/")
    parsed = urlparse(url)
    if (
        parsed.scheme not in {"http", "https"}
        or not parsed.hostname
        or parsed.username
        or parsed.password
        or parsed.query
        or parsed.fragment
    ):
        raise EtimsValidationError("VSCU endpoint must be a plain local HTTP(S) URL.")
    if parsed.path not in {"", "/"}:
        raise EtimsValidationError("VSCU endpoint must not include an application path.")
    try:
        port = parsed.port
    except ValueError as exc:
        raise EtimsValidationError("VSCU endpoint contains an invalid port.") from exc
    if port is not None and not (1 <= port <= 65535):
        raise EtimsValidationError("VSCU endpoint contains an invalid port.")
    if resolve_host:
        _resolve_private_vscu_host(parsed.hostname, port)
    return url


def validate_vscu_base_url(value: Any) -> str:
    return _validate_vscu_base_url(value, resolve_host=True)


def _configured_base_url(config: Any, *, resolve_host: bool) -> Optional[str]:
    """Return the validated endpoint for the configured integration method."""
    try:
        method = normalise_integration_method(
            getattr(config, "integration_method", "OSCU")
        )
        if method == "OSCU":
            return _canonical_oscu_url(getattr(config, "environment", "sandbox"))
        return _validate_vscu_base_url(
            getattr(config, "api_base_url", None)
            or settings.etims_vscu_default_base_url,
            resolve_host=resolve_host,
        )
    except EtimsValidationError:
        return None


def configured_base_url(config: Any) -> Optional[str]:
    return _configured_base_url(config, resolve_host=True)


def configuration_fields_complete(config: Any) -> bool:
    if config is None:
        return False
    try:
        validate_kra_pin(getattr(config, "kra_pin", None), required=True)
        validate_branch_id(getattr(config, "branch_id", None), required=True)
        validate_device_serial(getattr(config, "device_serial", None), required=True)
        validate_default_tax_type(getattr(config, "default_tax_type", "D"))
        _configured_base_url(config, resolve_host=False)
        return True
    except EtimsValidationError:
        return False


def configuration_is_verified(config: Any) -> bool:
    return bool(
        config
        and getattr(config, "enabled", False)
        and str(getattr(config, "connection_state", "")).upper() == "VERIFIED"
        and configuration_fields_complete(config)
    )


def _number(value: Any, default: float = 0.0) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def _decimal(value: Any, default: str = "0") -> Decimal:
    try:
        return Decimal(str(value))
    except (InvalidOperation, TypeError, ValueError):
        return Decimal(default)


def _round_money(value: Decimal) -> Decimal:
    return value.quantize(MONEY_STEP, rounding=ROUND_HALF_UP)


def _money_float(value: Decimal) -> float:
    return float(_round_money(value))


def _money(value: Any) -> float:
    return _money_float(_decimal(value))


def _tax_type_for_rate(rate: float, default_tax_type: str) -> str:
    if abs(rate - 16.0) < 0.01:
        return "B"
    if abs(rate - 8.0) < 0.01:
        return "E"
    if abs(rate) < 0.01:
        code = validate_default_tax_type(default_tax_type)
        return code if code in {"A", "C", "D"} else "D"
    raise EtimsValidationError(
        "eTIMS supports 16% VAT, 8% VAT, zero-rated, exempt and non-VAT sales. "
        f"The invoice uses an unsupported tax rate ({rate:g}%)."
    )


def _to_kra_time(value: datetime) -> datetime:
    if value.tzinfo is None:
        value = value.replace(tzinfo=timezone.utc)
    return value.astimezone(KRA_TIMEZONE)


def _kra_datetime(value: datetime, include_time: bool = True) -> str:
    return _to_kra_time(value).strftime(
        "%Y%m%d%H%M%S" if include_time else "%Y%m%d"
    )


def _parse_kra_datetime(value: Any) -> Optional[datetime]:
    text = str(value or "").strip()
    if not text:
        return None
    for fmt in ("%Y%m%d%H%M%S", "%Y-%m-%d %H:%M:%S", "%Y-%m-%dT%H:%M:%S"):
        try:
            return datetime.strptime(text, fmt)
        except ValueError:
            continue
    try:
        parsed = datetime.fromisoformat(text.replace("Z", "+00:00"))
    except ValueError:
        return None
    return _to_kra_time(parsed).replace(tzinfo=None)


def _find_value(value: Any, keys: Iterable[str]) -> Optional[Any]:
    wanted = {key.lower() for key in keys}
    if isinstance(value, dict):
        for key, item in value.items():
            if str(key).lower() in wanted and item not in (None, ""):
                return item
        for item in value.values():
            found = _find_value(item, keys)
            if found not in (None, ""):
                return found
    elif isinstance(value, list):
        for item in value:
            found = _find_value(item, keys)
            if found not in (None, ""):
                return found
    return None


def _result_code(payload: Any) -> Optional[str]:
    value = _find_value(payload, ("resultCd", "resultCode"))
    return None if value is None else str(value).strip()


def _result_message(payload: Any) -> str:
    value = _find_value(payload, ("resultMsg", "resultMessage", "message"))
    return str(value or "KRA returned no message.").strip()[:500]


def _require_success(payload: Any) -> None:
    code = _result_code(payload)
    if code is None:
        raise EtimsTransportError("KRA response did not contain a result code.")
    if code != "000":
        raise EtimsRejectedError(
            f"KRA rejected the request ({code}): {_result_message(payload)}"
        )


def _data_block(payload: Any) -> Dict[str, Any]:
    if isinstance(payload, dict):
        data = payload.get("data")
        if isinstance(data, dict):
            return data
    return {}


def _oscu_headers(config: Any, cmc_key: Optional[str]) -> Dict[str, str]:
    headers = {"Content-Type": "application/json", "Accept": "application/json"}
    if cmc_key:
        # KRA's OSCU samples are inconsistent about body vs headers. Sending
        # the identifying values in both places is the interoperable approach.
        headers.update(
            {
                "tin": validate_kra_pin(config.kra_pin, required=True) or "",
                "bhfId": validate_branch_id(config.branch_id, required=True) or "00",
                "cmcKey": cmc_key,
            }
        )
    return headers


async def _post_json(
    url: str,
    payload: Dict[str, Any],
    *,
    headers: Optional[Dict[str, str]] = None,
) -> Any:
    try:
        async with httpx.AsyncClient(
            timeout=settings.etims_request_timeout_seconds,
            follow_redirects=False,
        ) as client:
            response = await client.post(url, json=payload, headers=headers or {})
    except Exception as exc:
        raise EtimsTransportError(f"Could not reach the eTIMS endpoint: {exc}") from exc

    if response.status_code in {301, 302, 303, 307, 308}:
        raise EtimsTransportError("The eTIMS endpoint attempted an unsafe redirect.")
    if response.status_code >= 500:
        raise EtimsTransportError(
            f"eTIMS endpoint returned HTTP {response.status_code}."
        )
    if response.status_code >= 400:
        raise EtimsRejectedError(
            f"eTIMS endpoint rejected the request (HTTP {response.status_code})."
        )
    try:
        return response.json()
    except (json.JSONDecodeError, ValueError) as exc:
        raise EtimsTransportError("eTIMS endpoint returned a non-JSON response.") from exc


def _credential_updates(payload: Any, config: Any) -> Dict[str, Optional[str]]:
    data = _data_block(payload)
    cmc_key = _find_value(data, ("cmcKey", "cmc_key")) or _find_value(
        payload, ("cmcKey", "cmc_key")
    )
    sign_key = _find_value(data, ("signKey", "sign_key")) or _find_value(
        payload, ("signKey", "sign_key")
    )
    intrl_key = _find_value(data, ("intrlKey", "intrl_key")) or _find_value(
        payload, ("intrlKey", "intrl_key")
    )
    return {
        "cmc_key": str(cmc_key) if cmc_key else None,
        "sign_key": str(sign_key) if sign_key else None,
        "intrl_key": str(intrl_key) if intrl_key else None,
    }


def _identity_updates(payload: Any, config: Any) -> Dict[str, Optional[str]]:
    data = _data_block(payload)
    taxpayer_name = _find_value(data, ("taxprNm", "taxpayerName", "businessName"))
    branch_name = _find_value(data, ("bhfNm", "branchName"))
    device_id = _find_value(data, ("dvcId", "deviceId"))
    sdc_id = _find_value(data, ("sdcId", "sdicId", "cuNo"))
    mrc_no = _find_value(data, ("mrcNo", "mrcNumber"))
    return {
        "taxpayer_name": (
            str(taxpayer_name).strip()[:160]
            if taxpayer_name
            else getattr(config, "taxpayer_name", None)
        ),
        "branch_name": (
            str(branch_name).strip()[:120]
            if branch_name
            else getattr(config, "branch_name", None)
        ),
        "device_id": (
            str(device_id).strip()[:64]
            if device_id
            else getattr(config, "device_id", None)
        ),
        "sdc_id": (
            str(sdc_id).strip()[:64]
            if sdc_id
            else getattr(config, "sdc_id", None)
        ),
        "mrc_no": (
            str(mrc_no).strip()[:64]
            if mrc_no
            else getattr(config, "mrc_no", None)
        ),
    }


def _walk_mappings(value: Any) -> Iterable[Dict[str, Any]]:
    if isinstance(value, dict):
        yield value
        for item in value.values():
            yield from _walk_mappings(item)
    elif isinstance(value, list):
        for item in value:
            yield from _walk_mappings(item)


def _branch_identity(payload: Any, branch: str) -> Optional[Dict[str, str]]:
    """Find the verified branch in KRA's ``bhfList`` response."""

    for mapping in _walk_mappings(payload):
        branch_id = next(
            (
                item
                for key, item in mapping.items()
                if str(key).lower() in {"bhfid", "branchid"}
            ),
            None,
        )
        if str(branch_id or "").strip() != branch:
            continue
        branch_name = next(
            (
                item
                for key, item in mapping.items()
                if str(key).lower() in {"bhfnm", "branchname"}
            ),
            None,
        )
        return {
            "branch_id": branch,
            "branch_name": str(branch_name or "").strip()[:120],
        }
    return None


def _certification_fields(payload: Any, config: Any) -> Dict[str, Any]:
    data = _data_block(payload)
    receipt_number = _find_value(data, ("curRcptNo", "rcptNo", "receiptNo"))
    signature = _find_value(data, ("rcptSign", "receiptSignature", "signature"))
    internal_data = _find_value(data, ("intrlData", "internalData"))
    raw_sdc_datetime = _find_value(
        data,
        ("sdcDateTime", "sdcDt", "VSCURcptPbctDate", "receiptPublishedDate"),
    )
    parsed_sdc_datetime = _parse_kra_datetime(raw_sdc_datetime)
    control_unit = _find_value(data, ("cuNo", "sdcId", "sdicId")) or getattr(
        config, "sdc_id", None
    )
    return {
        "receipt_number": str(receipt_number) if receipt_number else None,
        "signature": str(signature) if signature else None,
        "internal_data": str(internal_data) if internal_data else None,
        "sdc_datetime": (
            parsed_sdc_datetime.strftime("%Y%m%d%H%M%S")
            if parsed_sdc_datetime
            else None
        ),
        "control_unit_number": str(control_unit) if control_unit else None,
    }


def build_kra_qr(
    *,
    kra_timestamp: str,
    control_unit_number: Optional[str],
    receipt_number: Optional[str],
    internal_data: Optional[str],
    signature: Optional[str],
) -> Optional[str]:
    """Build the official KRA QR payload from the signed receipt timestamp."""

    values = (control_unit_number, receipt_number, internal_data, signature)
    if not all(values):
        return None
    parsed = _parse_kra_datetime(kra_timestamp)
    if parsed is None:
        return None
    return "#".join(
        [
            parsed.strftime("%d%m%Y"),
            parsed.strftime("%H%M%S"),
            str(control_unit_number),
            str(receipt_number),
            str(internal_data),
            str(signature),
        ]
    )


def _validate_item_field(
    value: Any,
    *,
    label: str,
    pattern: str,
    index: int,
    description: str,
    required: bool = True,
) -> Optional[str]:
    cleaned = str(value or "").strip().upper()
    if not cleaned:
        if required:
            raise EtimsValidationError(
                f"Line {index} ({description or 'item'}) needs a registered {label}. "
                "Select the value assigned by KRA; InvoiceSnap does not invent KRA item metadata."
            )
        return None
    if not re.fullmatch(pattern, cleaned):
        raise EtimsValidationError(
            f"Line {index} has an invalid {label}. Check the registered KRA value."
        )
    return cleaned


def build_sales_payload(
    invoice: Any,
    config: Any,
    kra_invoice_number: int,
) -> Dict[str, Any]:
    """Build an official KRA sales request body for OSCU or VSCU."""

    method = normalise_integration_method(
        getattr(config, "integration_method", "OSCU")
    )
    pin = validate_kra_pin(getattr(config, "kra_pin", None), required=True)
    branch = validate_branch_id(getattr(config, "branch_id", None), required=True)
    validate_device_serial(getattr(config, "device_serial", None), required=True)
    buyer_pin = validate_kra_pin(getattr(invoice, "client_kra_pin", None))

    issued_at = getattr(invoice, "created_at", None) or datetime.utcnow()
    rate = _number(getattr(invoice, "tax_rate", 0.0))
    tax_type = _tax_type_for_rate(rate, getattr(config, "default_tax_type", "D"))
    rate_decimal = Decimal(str(rate))
    gross_factor = Decimal("1") + rate_decimal / Decimal("100")
    included_tax_factor = rate_decimal / (Decimal("100") + rate_decimal)

    subtotal = _round_money(_decimal(getattr(invoice, "subtotal", 0.0)))
    tax_amount = _round_money(_decimal(getattr(invoice, "tax_amount", 0.0)))
    total = _round_money(_decimal(getattr(invoice, "total", 0.0)))
    if total <= 0:
        total = _round_money(subtotal + tax_amount)
    if abs((subtotal + tax_amount) - total) > Decimal("0.05"):
        raise EtimsValidationError(
            "Invoice subtotal and tax do not add up to the stated total. "
            "Correct the invoice before sending it to KRA."
        )

    invoice_items = list(getattr(invoice, "items", []) or [])
    if not invoice_items:
        raise EtimsValidationError(
            "An eTIMS sale must contain at least one invoice line."
        )

    item_list = []
    calculated_net = Decimal("0")
    calculated_tax = Decimal("0")
    calculated_gross = Decimal("0")
    for index, item in enumerate(invoice_items, start=1):
        description = str(getattr(item, "description", None) or "").strip()
        if not description:
            raise EtimsValidationError(f"Line {index} needs an item description.")
        quantity = _decimal(getattr(item, "quantity", 0))
        unit_price_net = _decimal(getattr(item, "unit_price", 0))
        if quantity <= 0:
            raise EtimsValidationError(f"Line {index} quantity must be greater than zero.")
        if unit_price_net < 0:
            raise EtimsValidationError(f"Line {index} price cannot be negative.")

        item_code = _validate_item_field(
            getattr(item, "kra_item_code", None),
            label="KRA item code",
            pattern=ITEM_CODE_PATTERN,
            index=index,
            description=description,
        )
        item_class_code = _validate_item_field(
            getattr(item, "kra_item_class_code", None),
            label="KRA item classification code",
            pattern=ITEM_CLASS_PATTERN,
            index=index,
            description=description,
        )
        unit_code = _validate_item_field(
            getattr(item, "kra_unit_code", None),
            label="KRA quantity unit code",
            pattern=UNIT_CODE_PATTERN,
            index=index,
            description=description,
            required=False,
        ) or "U"

        line_net = _round_money(quantity * unit_price_net)
        gross_unit_price = _round_money(unit_price_net * gross_factor)
        line_gross = _round_money(quantity * gross_unit_price)
        line_tax = _round_money(line_gross * included_tax_factor) if rate else Decimal("0")
        calculated_net += line_net
        calculated_tax += line_tax
        calculated_gross += line_gross
        item_list.append(
            {
                "itemSeq": index,
                "itemCd": item_code,
                "itemClsCd": item_class_code,
                "itemNm": description[:200],
                "pkgUnitCd": "NT",
                "pkg": 1,
                "qtyUnitCd": unit_code,
                "qty": _money_float(quantity),
                "prc": _money_float(gross_unit_price),
                "splyAmt": _money_float(line_gross),
                "dcRt": 0,
                "dcAmt": 0,
                "taxTyCd": tax_type,
                "taxblAmt": _money_float(line_gross),
                "taxAmt": _money_float(line_tax),
                "totAmt": _money_float(line_gross),
            }
        )

    calculated_net = _round_money(calculated_net)
    calculated_tax = _round_money(calculated_tax)
    calculated_gross = _round_money(calculated_gross)
    if abs(calculated_net - subtotal) > Decimal("0.05"):
        raise EtimsValidationError(
            "Invoice subtotal does not match the line items. Correct the invoice before sending it to KRA."
        )
    if abs(calculated_tax - tax_amount) > Decimal("0.05"):
        raise EtimsValidationError(
            "Invoice tax amount does not match the line items. Correct the invoice before sending it to KRA."
        )
    if abs(calculated_gross - total) > Decimal("0.05"):
        raise EtimsValidationError(
            "The KRA tax-inclusive total does not match the invoice total. "
            "Check the tax rate and line totals before sending it to KRA."
        )

    tax_buckets = {code: Decimal("0") for code in "ABCDE"}
    tax_amounts = {code: Decimal("0") for code in "ABCDE"}
    tax_rates = {code: Decimal("0") for code in "ABCDE"}
    tax_buckets[tax_type] = calculated_gross
    tax_amounts[tax_type] = calculated_tax
    tax_rates[tax_type] = rate_decimal

    business_name = (
        getattr(invoice, "business_name", None)
        or getattr(config, "taxpayer_name", None)
        or "InvoiceSnap"
    )[:60]
    receipt_business_name = business_name[:20]
    status_value = getattr(getattr(invoice, "status", ""), "value", getattr(invoice, "status", ""))
    paid = str(status_value).lower() == "paid"
    payload: Dict[str, Any] = {
        "tin": pin,
        "bhfId": branch,
        "trdInvcNo": str(getattr(invoice, "invoice_number", None) or kra_invoice_number)[:50],
        "invcNo": int(kra_invoice_number),
        "orgInvcNo": 0,
        "custTin": buyer_pin,
        "custNm": (getattr(invoice, "client_name", None) or "Customer")[:60],
        "salesTyCd": "N",
        "rcptTyCd": "S",
        "pmtTyCd": "01" if paid else "02",
        "salesSttsCd": "02",
        "cfmDt": _kra_datetime(issued_at),
        "salesDt": _kra_datetime(issued_at, include_time=False),
        "stockRlsDt": _kra_datetime(issued_at),
        "cnclReqDt": None,
        "cnclDt": None,
        "rfdDt": None,
        "rfdRsnCd": None,
        "totItemCnt": len(item_list),
        "taxblAmtA": _money_float(tax_buckets["A"]),
        "taxblAmtB": _money_float(tax_buckets["B"]),
        "taxblAmtC": _money_float(tax_buckets["C"]),
        "taxblAmtD": _money_float(tax_buckets["D"]),
        "taxblAmtE": _money_float(tax_buckets["E"]),
        "taxRtA": _money_float(tax_rates["A"]),
        "taxRtB": _money_float(tax_rates["B"]),
        "taxRtC": _money_float(tax_rates["C"]),
        "taxRtD": _money_float(tax_rates["D"]),
        "taxRtE": _money_float(tax_rates["E"]),
        "taxAmtA": _money_float(tax_amounts["A"]),
        "taxAmtB": _money_float(tax_amounts["B"]),
        "taxAmtC": _money_float(tax_amounts["C"]),
        "taxAmtD": _money_float(tax_amounts["D"]),
        "taxAmtE": _money_float(tax_amounts["E"]),
        "totTaxblAmt": _money_float(calculated_gross),
        "totTaxAmt": _money_float(calculated_tax),
        "totAmt": _money_float(calculated_gross),
        "prchrAcptcYn": "N",
        "remark": (getattr(invoice, "notes", None) or "")[:400] or None,
        "regrId": pin[:20],
        "regrNm": business_name,
        "modrId": pin[:20],
        "modrNm": business_name,
        "receipt": {
            "custTin": buyer_pin,
            "custMblNo": (
                str(getattr(invoice, "client_phone", None) or "").strip()[:20]
                or None
            ),
            "rcptPbctDt": _kra_datetime(issued_at),
            "trdeNm": receipt_business_name,
            "adrs": (getattr(invoice, "business_address", None) or "")[:200],
            "topMsg": None,
            "btmMsg": None,
            "prchrAcptcYn": "N",
        },
        "itemList": item_list,
    }

    if method == "OSCU":
        cmc_key = decrypt_secret(getattr(config, "cmc_key_encrypted", None))
        if not cmc_key:
            raise EtimsValidationError(
                "This OSCU device has not been initialized. Verify the eTIMS connection first."
            )
        payload["cmcKey"] = cmc_key
    return payload


class EtimsService:
    @staticmethod
    async def verify(config: Any) -> Dict[str, Any]:
        """Initialize or validate the configured KRA device.

        Returns identity and credential updates for the caller to persist. A
        successful call does not enable production submission by itself.
        """

        method = normalise_integration_method(
            getattr(config, "integration_method", "OSCU")
        )
        pin = validate_kra_pin(getattr(config, "kra_pin", None), required=True)
        branch = validate_branch_id(getattr(config, "branch_id", None), required=True)
        serial = validate_device_serial(
            getattr(config, "device_serial", None), required=True
        )

        if method == "OSCU":
            base_url = _canonical_oscu_url(getattr(config, "environment", "sandbox"))
            existing_cmc = decrypt_secret(getattr(config, "cmc_key_encrypted", None))
            if existing_cmc:
                last_request_time = _kra_datetime(datetime.now(timezone.utc))
                response = await _post_json(
                    base_url + OSCU_BRANCH_PATH,
                    {
                        "tin": pin,
                        "bhfId": branch,
                        "cmcKey": existing_cmc,
                        "lastReqDt": last_request_time,
                    },
                    headers=_oscu_headers(config, existing_cmc),
                )
                _require_success(response)
                identity = _identity_updates(response, config)
                branch_identity = _branch_identity(response, branch)
                if branch_identity is None:
                    raise EtimsRejectedError(
                        "KRA returned success but did not confirm the configured "
                        f"branch {branch}. Check the branch ID and device registration."
                    )
                if branch_identity["branch_name"]:
                    identity["branch_name"] = branch_identity["branch_name"]
                return {
                    "message": "OSCU device verified with KRA.",
                    "credentials": {},
                    "identity": identity,
                    "raw_response": redact_secrets(response),
                }

            response = await _post_json(
                base_url + OSCU_INIT_PATH,
                {"tin": pin, "bhfId": branch, "dvcSrlNo": serial},
            )
            _require_success(response)
            credentials = _credential_updates(response, config)
            if not credentials["cmc_key"]:
                raise EtimsRejectedError(
                    "KRA accepted the request but did not return an OSCU cmcKey."
                )
            return {
                "message": "OSCU device initialized and verified with KRA.",
                "credentials": credentials,
                "identity": _identity_updates(response, config),
                "raw_response": redact_secrets(response),
            }

        base_url = validate_vscu_base_url(
            getattr(config, "api_base_url", None)
            or settings.etims_vscu_default_base_url
        )
        response = await _post_json(
            base_url + VSCU_INIT_PATH,
            {"tin": pin, "bhfId": branch, "dvcSrlNo": serial},
        )
        _require_success(response)
        return {
            "message": "VSCU device initialized and verified locally.",
            "credentials": _credential_updates(response, config),
            "identity": _identity_updates(response, config),
            "raw_response": redact_secrets(response),
        }

    @staticmethod
    async def submit_sales(
        config: Any,
        invoice: Any,
        kra_invoice_number: int,
    ) -> Dict[str, Any]:
        """Submit one invoice through the configured KRA protocol."""

        method = normalise_integration_method(
            getattr(config, "integration_method", "OSCU")
        )
        payload = build_sales_payload(invoice, config, kra_invoice_number)
        base_url = configured_base_url(config)
        if not base_url:
            raise EtimsValidationError("The eTIMS endpoint is not valid for this business.")

        headers = {"Content-Type": "application/json", "Accept": "application/json"}
        if method == "OSCU":
            cmc_key = decrypt_secret(getattr(config, "cmc_key_encrypted", None))
            if not cmc_key:
                raise EtimsValidationError("OSCU device credentials are missing.")
            headers = _oscu_headers(config, cmc_key)
            path = OSCU_SALES_PATH
        else:
            path = VSCU_SALES_PATH

        response = await _post_json(base_url + path, payload, headers=headers)
        _require_success(response)

        cert = _certification_fields(response, config)
        certified = bool(
            cert["signature"]
            and cert["internal_data"]
            and cert["receipt_number"]
            and cert["sdc_datetime"]
            and cert["control_unit_number"]
        )
        # The QR must use KRA's signed publication timestamp, never the local
        # invoice creation time. A response containing a QR without all fiscal
        # fields is still not enough to call the invoice certified.
        qr_code = (
            build_kra_qr(
                kra_timestamp=cert["sdc_datetime"],
                control_unit_number=cert["control_unit_number"],
                receipt_number=cert["receipt_number"],
                internal_data=cert["internal_data"],
                signature=cert["signature"],
            )
            if certified
            else None
        )

        return {
            "status": "certified" if certified else "submitted",
            "signature": cert["signature"],
            "control_unit_number": cert["control_unit_number"],
            "receipt_number": cert["receipt_number"],
            "internal_data": cert["internal_data"],
            "sdc_datetime": cert["sdc_datetime"],
            "qr_code": str(qr_code) if qr_code else None,
            "message": _result_message(response),
            "request_payload": redact_secrets(payload),
            "raw_response": redact_secrets(response),
        }

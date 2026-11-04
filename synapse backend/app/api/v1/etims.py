from datetime import datetime
from typing import List
from uuid import UUID

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status
from sqlalchemy.orm import Session

from app.core.database import get_db
from app.core.security import get_current_user
from app.models.models import EtimsConfiguration, EtimsSubmission, Invoice, User
from app.models.schemas import EtimsSubmissionResponse
from app.schemas.etims import (
    EtimsConfigurationResponse,
    EtimsConfigurationUpdate,
    EtimsScanExtractRequest,
    EtimsScanExtractResponse,
    EtimsVerificationResponse,
)
from app.services.etims import (
    EtimsError,
    EtimsRejectedError,
    EtimsService,
    EtimsTransportError,
    EtimsValidationError,
    configuration_fields_complete,
    normalise_integration_method,
    validate_branch_id,
    validate_default_tax_type,
    validate_device_serial,
    validate_kra_pin,
    validate_vscu_base_url,
)
from app.services.etims_integration import (
    configuration_is_ready,
    enqueue_invoice_submission,
    get_configuration,
)
from app.services.etims_scan import (
    DocumentExtractionUnavailable,
    extract_etims_details,
    extract_text_from_pdf,
    transcribe_image_with_vision,
)
from app.services.etims_secrets import encrypt_secret

router = APIRouter(prefix="/etims", tags=["etims"])


def _configuration_response(
    owner_id: UUID,
    config: EtimsConfiguration | None,
    user: User,
) -> EtimsConfigurationResponse:
    if config is None:
        return EtimsConfigurationResponse(
            owner_id=owner_id,
            enabled=False,
            kra_pin=user.kra_pin,
            branch_id=user.etims_branch_id or "00",
            device_serial=user.etims_device_sn,
            connection_state="INCOMPLETE",
            ready=False,
        )
    if not config.enabled:
        state = "DISABLED"
    elif not configuration_fields_complete(config):
        state = "INCOMPLETE"
    else:
        state = str(config.connection_state or "CONFIGURED").upper()
    return EtimsConfigurationResponse(
        id=config.id,
        owner_id=owner_id,
        enabled=config.enabled,
        environment=config.environment,
        integration_method=config.integration_method or "OSCU",
        connection_state=state,
        kra_pin=config.kra_pin,
        branch_id=config.branch_id,
        device_serial=config.device_serial,
        taxpayer_name=config.taxpayer_name,
        branch_name=config.branch_name,
        device_id=config.device_id,
        sdc_id=config.sdc_id,
        mrc_no=config.mrc_no,
        api_base_url=config.api_base_url,
        has_cmc_key=bool(config.cmc_key_encrypted),
        has_sign_key=bool(config.sign_key_encrypted),
        has_intrl_key=bool(config.intrl_key_encrypted),
        default_tax_type=config.default_tax_type,
        next_invoice_number=config.next_invoice_number,
        ready=configuration_is_ready(config),
        last_error=config.last_error,
        last_checked_at=config.last_checked_at,
        last_verified_at=config.last_verified_at,
        created_at=config.created_at,
        updated_at=config.updated_at,
    )


@router.get("/config", response_model=EtimsConfigurationResponse)
def read_configuration(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    config = get_configuration(db, current_user.id)
    return _configuration_response(current_user.id, config, current_user)


@router.put("/config", response_model=EtimsConfigurationResponse)
def update_configuration(
    payload: EtimsConfigurationUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Save per-business settings locally. This never calls KRA."""

    config = get_configuration(db, current_user.id)
    if config is None:
        config = EtimsConfiguration(owner_id=current_user.id)
        db.add(config)
        db.flush()

    try:
        pin = validate_kra_pin(payload.kra_pin)
        branch = validate_branch_id(payload.branch_id, required=True)
        serial = validate_device_serial(payload.device_serial)
        method = normalise_integration_method(payload.integration_method)
        tax_type = validate_default_tax_type(payload.default_tax_type)
        vscu_url = (
            validate_vscu_base_url(payload.api_base_url)
            if method == "VSCU" and payload.api_base_url
            else None
        )
    except EtimsValidationError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc

    connection_changed = any(
        [
            (config.kra_pin or None) != pin,
            (config.branch_id or "00") != branch,
            (config.device_serial or None) != serial,
            (config.environment or "sandbox") != payload.environment,
            (config.integration_method or "OSCU") != method,
            (config.api_base_url or None) != vscu_url,
            payload.clear_credentials,
        ]
    )

    config.enabled = payload.enabled
    config.environment = payload.environment
    config.integration_method = method
    config.kra_pin = pin
    config.branch_id = branch
    config.device_serial = serial
    config.default_tax_type = tax_type
    config.api_base_url = vscu_url if method == "VSCU" else None
    if payload.taxpayer_name is not None:
        config.taxpayer_name = payload.taxpayer_name.strip()[:160] or None

    if connection_changed:
        config.cmc_key_encrypted = None
        config.sign_key_encrypted = None
        config.intrl_key_encrypted = None
        config.device_id = None
        config.sdc_id = None
        config.mrc_no = None
        config.last_verified_at = None
        config.last_error = None

    if not payload.enabled:
        config.connection_state = "DISABLED"
    elif connection_changed or not config.last_verified_at:
        config.connection_state = (
            "CONFIGURED" if configuration_fields_complete(config) else "INCOMPLETE"
        )
    else:
        config.connection_state = "VERIFIED"

    db.add(config)
    db.commit()
    db.refresh(config)
    return _configuration_response(current_user.id, config, current_user)


@router.post("/config/verify", response_model=EtimsVerificationResponse)
async def verify_configuration(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Initialize/validate the device with KRA. Never runs on invoice saves."""

    config = get_configuration(db, current_user.id)
    if config is None:
        raise HTTPException(status_code=404, detail="Save eTIMS settings first.")
    if not config.enabled:
        raise HTTPException(
            status_code=409,
            detail="Enable eTIMS for this business before verifying the device.",
        )
    if not configuration_fields_complete(config):
        raise HTTPException(
            status_code=422,
            detail=(
                "KRA PIN, branch ID, device serial and a valid endpoint are "
                "required before verification."
            ),
        )

    config.connection_state = "PENDING_VERIFICATION"
    config.last_error = None
    db.add(config)
    db.commit()
    db.refresh(config)

    try:
        result = await EtimsService.verify(config)
    except (EtimsRejectedError, EtimsValidationError) as exc:
        config.connection_state = "ERROR"
        config.last_error = str(exc)
        config.last_checked_at = datetime.utcnow()
        db.add(config)
        db.commit()
        db.refresh(config)
        return EtimsVerificationResponse(
            success=False,
            state="ERROR",
            message=str(exc),
            configuration=_configuration_response(current_user.id, config, current_user),
        )
    except EtimsTransportError as exc:
        config.connection_state = "ERROR"
        config.last_error = str(exc)
        config.last_checked_at = datetime.utcnow()
        db.add(config)
        db.commit()
        db.refresh(config)
        return EtimsVerificationResponse(
            success=False,
            state="ERROR",
            message=(
                "KRA could not be reached. InvoiceSnap remains fully usable; "
                "try verification again later."
            ),
            configuration=_configuration_response(current_user.id, config, current_user),
        )
    except EtimsError as exc:
        config.connection_state = "ERROR"
        config.last_error = str(exc)
        config.last_checked_at = datetime.utcnow()
        db.add(config)
        db.commit()
        db.refresh(config)
        return EtimsVerificationResponse(
            success=False,
            state="ERROR",
            message=str(exc),
            configuration=_configuration_response(current_user.id, config, current_user),
        )

    credentials = result.get("credentials") or {}
    if credentials.get("cmc_key"):
        config.cmc_key_encrypted = encrypt_secret(credentials["cmc_key"])
    if credentials.get("sign_key"):
        config.sign_key_encrypted = encrypt_secret(credentials["sign_key"])
    if credentials.get("intrl_key"):
        config.intrl_key_encrypted = encrypt_secret(credentials["intrl_key"])

    identity = result.get("identity") or {}
    for field in ("taxpayer_name", "branch_name", "device_id", "sdc_id", "mrc_no"):
        value = identity.get(field)
        if value:
            setattr(config, field, str(value)[:160])

    if config.integration_method == "OSCU" and not config.cmc_key_encrypted:
        config.connection_state = "ERROR"
        config.last_error = "KRA verification did not return an OSCU device key."
        message = config.last_error
        success = False
    else:
        config.connection_state = "VERIFIED"
        config.last_error = None
        config.last_verified_at = datetime.utcnow()
        message = str(result.get("message") or "eTIMS device verified.")
        success = True

    config.last_checked_at = datetime.utcnow()
    db.add(config)
    db.commit()
    db.refresh(config)
    return EtimsVerificationResponse(
        success=success,
        state=config.connection_state,
        message=message,
        configuration=_configuration_response(current_user.id, config, current_user),
    )


@router.post("/scan/extract", response_model=EtimsScanExtractResponse)
def extract_scan_details(
    payload: EtimsScanExtractRequest,
    current_user: User = Depends(get_current_user),
):
    """Parse scanned QR/OCR text. No values are invented or persisted here."""
    result = extract_etims_details(payload.text)
    return EtimsScanExtractResponse(**result)


@router.post("/scan/extract-document", response_model=EtimsScanExtractResponse)
async def extract_document_details(
    file: UploadFile = File(...),
    current_user: User = Depends(get_current_user),
):
    """Extract text from an uploaded text/JSON/PDF setup document.

    Image OCR uses on-device ML Kit in the mobile app. This endpoint provides a
    web/server fallback for PDFs and for image OCR when configured.
    """
    data = await file.read()
    if not data:
        raise HTTPException(status_code=422, detail="The uploaded file is empty.")
    if len(data) > 10 * 1024 * 1024:
        raise HTTPException(status_code=413, detail="The uploaded file is too large (maximum 10 MB).")

    filename = (file.filename or "").lower()
    content_type = (file.content_type or "").lower()
    try:
        if filename.endswith((".txt", ".json")) or content_type.startswith("text/"):
            text = data.decode("utf-8", errors="replace")
        elif filename.endswith(".pdf") or content_type == "application/pdf":
            text = extract_text_from_pdf(data)
        elif content_type.startswith("image/") or filename.endswith(
            (".png", ".jpg", ".jpeg", ".webp")
        ):
            mime = content_type if content_type.startswith("image/") else "image/jpeg"
            text = await transcribe_image_with_vision(data, mime)
        else:
            raise HTTPException(
                status_code=415,
                detail="Upload an image, PDF, TXT or JSON eTIMS document.",
            )
    except DocumentExtractionUnavailable as exc:
        raise HTTPException(status_code=501, detail=str(exc)) from exc
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc

    if not (text or "").strip():
        raise HTTPException(
            status_code=422,
            detail="No readable text was found in this document.",
        )
    return EtimsScanExtractResponse(**extract_etims_details(text))


@router.get("/submissions", response_model=List[EtimsSubmissionResponse])
def read_submissions(
    limit: int = 50,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    return (
        db.query(EtimsSubmission)
        .filter(EtimsSubmission.owner_id == current_user.id)
        .order_by(EtimsSubmission.updated_at.desc())
        .limit(max(1, min(limit, 200)))
        .all()
    )


@router.get(
    "/invoices/{invoice_id}/submission",
    response_model=EtimsSubmissionResponse,
)
def read_invoice_submission(
    invoice_id: UUID,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    invoice = (
        db.query(Invoice)
        .filter(Invoice.id == invoice_id, Invoice.owner_id == current_user.id)
        .first()
    )
    if invoice is None:
        raise HTTPException(status_code=404, detail="Invoice not found")
    if invoice.etims_submission is None:
        raise HTTPException(status_code=404, detail="No eTIMS submission yet")
    return invoice.etims_submission


@router.post(
    "/invoices/{invoice_id}/submit",
    response_model=EtimsSubmissionResponse,
    status_code=status.HTTP_202_ACCEPTED,
)
def queue_invoice_submission(
    invoice_id: UUID,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    invoice = (
        db.query(Invoice)
        .filter(Invoice.id == invoice_id, Invoice.owner_id == current_user.id)
        .first()
    )
    if invoice is None:
        raise HTTPException(status_code=404, detail="Invoice not found")

    config = get_configuration(db, current_user.id)
    if not configuration_is_ready(config):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                "eTIMS is not verified for this business. Save and verify its "
                "KRA PIN, branch and device configuration first."
            ),
        )

    existing_status = (
        invoice.etims_submission.status
        if invoice.etims_submission is not None
        else None
    )
    if existing_status in {"certified", "submitted", "stale"}:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                "This invoice already has a KRA submission. Do not resend it "
                "under the same KRA invoice number; use an eTIMS correction if needed."
            ),
        )

    submission = enqueue_invoice_submission(db, invoice, force=True)
    if submission is None:
        raise HTTPException(status_code=409, detail="eTIMS is not verified")
    db.refresh(submission)
    return submission

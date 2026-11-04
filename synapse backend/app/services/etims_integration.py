"""Queue-backed eTIMS integration service.

InvoiceSnap owns the invoice. This module only mirrors issued invoices into
KRA and records the independent certification result. Every public function is
scoped by owner_id so one business can never read or submit another business's
configuration or invoices.
"""

from __future__ import annotations

import json
import logging
import uuid
from datetime import datetime, timedelta
from typing import Any, Dict, Optional

from sqlalchemy import or_
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.database import SessionLocal
from app.core.queue import TaskQueue
from app.models.models import EtimsConfiguration, EtimsSubmission, Invoice
from app.services.etims import (
    EtimsError,
    EtimsRejectedError,
    EtimsService,
    EtimsTransportError,
    EtimsValidationError,
    configuration_fields_complete,
    configuration_is_verified,
)

logger = logging.getLogger(__name__)


def get_configuration(db: Session, owner_id: Any) -> Optional[EtimsConfiguration]:
    return (
        db.query(EtimsConfiguration)
        .filter(EtimsConfiguration.owner_id == owner_id)
        .first()
    )


def configuration_is_ready(config: Optional[EtimsConfiguration]) -> bool:
    """Submission requires a successful KRA verification, not just form data."""
    return configuration_is_verified(config)


def configuration_state(config: Optional[EtimsConfiguration]) -> str:
    if config is None:
        return "INCOMPLETE"
    if not config.enabled:
        return "DISABLED"
    if not configuration_fields_complete(config):
        return "INCOMPLETE"
    state = str(config.connection_state or "INCOMPLETE").upper()
    if state not in {
        "INCOMPLETE",
        "CONFIGURED",
        "PENDING_VERIFICATION",
        "VERIFIED",
        "ERROR",
        "DISABLED",
    }:
        return "CONFIGURED"
    return state


def _queue_task(payload: Dict[str, Any]) -> None:
    TaskQueue(settings.queue_db_url).add_task("etims_submit", payload)


def enqueue_invoice_submission(
    db: Session,
    invoice: Invoice,
    *,
    force: bool = False,
) -> Optional[EtimsSubmission]:
    """Create/update the eTIMS record and queue a background submission.

    Queueing errors are stored on the separate eTIMS record and never raised to
    the invoice endpoint.
    """
    config = get_configuration(db, invoice.owner_id)
    if not configuration_is_ready(config):
        return None

    created = False
    submission = (
        db.query(EtimsSubmission)
        .filter(
            EtimsSubmission.invoice_id == invoice.id,
            EtimsSubmission.owner_id == invoice.owner_id,
        )
        .first()
    )
    if submission is None:
        submission = EtimsSubmission(
            invoice_id=invoice.id,
            owner_id=invoice.owner_id,
            status="pending",
            trader_invoice_number=invoice.invoice_number,
        )
        invoice.etims_submission = submission
        db.add(submission)
        created = True

    # A KRA receipt or certification is terminal for this KRA invoice number.
    # Re-queuing it would send the same sale twice.
    if submission.status in {"certified", "submitted", "stale"}:
        return submission
    if not created and submission.status in {"pending", "submitting"}:
        return submission
    if (
        not created
        and submission.status == "retry_scheduled"
        and not force
        and submission.next_retry_at
        and submission.next_retry_at > datetime.utcnow()
    ):
        return submission

    if submission.kra_invoice_number is None:
        submission.kra_invoice_number = int(config.next_invoice_number or 1)
        config.next_invoice_number = submission.kra_invoice_number + 1

    submission.status = "pending"
    submission.last_error = None
    submission.next_retry_at = datetime.utcnow()
    submission.trader_invoice_number = invoice.invoice_number
    db.add(config)
    db.add(submission)
    db.commit()
    db.refresh(submission)

    try:
        _queue_task({"submission_id": str(submission.id)})
    except Exception as exc:
        logger.exception("Could not queue eTIMS submission %s", submission.id)
        submission.status = "retry_scheduled"
        submission.last_error = f"Local eTIMS queue unavailable: {exc}"
        submission.next_retry_at = datetime.utcnow() + timedelta(seconds=30)
        db.add(submission)
        db.commit()
    return submission


def mark_invoice_changed(db: Session, invoice: Invoice) -> None:
    """Flag a KRA-accepted invoice as stale without blocking the edit."""
    submission = invoice.etims_submission
    if submission is None or submission.status not in {"certified", "submitted"}:
        return
    submission.status = "stale"
    submission.last_error = (
        "The invoice changed after it was sent to KRA. Do not resubmit the "
        "same KRA invoice number; issue an eTIMS credit/correction instead."
    )
    invoice.etims_status = "stale"
    db.add(submission)
    db.add(invoice)


def _retry_delay(attempts: int) -> datetime:
    seconds = min(3600, 30 * (2 ** max(0, attempts - 1)))
    return datetime.utcnow() + timedelta(seconds=seconds)


def requeue_due_submissions(
    db: Optional[Session] = None,
    *,
    limit: int = 100,
) -> int:
    """Re-enqueue due retries and recover abandoned ``submitting`` records.

    A queue outage can happen after the submission row is committed. This is
    called by the worker loop so those records eventually resume without any
    user action and without blocking invoice operations.
    """

    owns_session = db is None
    session = db or SessionLocal()
    now = datetime.utcnow()
    stale_before = now - timedelta(minutes=15)
    queued = 0
    try:
        candidates = (
            session.query(EtimsSubmission.id)
            .filter(
                or_(
                    (
                        (EtimsSubmission.status == "retry_scheduled")
                        & (
                            (EtimsSubmission.next_retry_at.is_(None))
                            | (EtimsSubmission.next_retry_at <= now)
                        )
                    ),
                    (
                        (EtimsSubmission.status == "submitting")
                        & (EtimsSubmission.submitted_at.is_not(None))
                        & (EtimsSubmission.submitted_at < stale_before)
                    ),
                )
            )
            .order_by(EtimsSubmission.updated_at.asc())
            .limit(max(1, min(limit, 500)))
            .all()
        )
        for (submission_id,) in candidates:
            changed = (
                session.query(EtimsSubmission)
                .filter(
                    EtimsSubmission.id == submission_id,
                    or_(
                        EtimsSubmission.status == "retry_scheduled",
                        (
                            (EtimsSubmission.status == "submitting")
                            & (EtimsSubmission.submitted_at < stale_before)
                        ),
                    ),
                )
                .update(
                    {
                        EtimsSubmission.status: "pending",
                        EtimsSubmission.next_retry_at: now,
                    },
                    synchronize_session=False,
                )
            )
            session.commit()
            if not changed:
                continue
            try:
                _queue_task({"submission_id": str(submission_id)})
                queued += 1
            except Exception as exc:
                logger.exception(
                    "Could not re-enqueue eTIMS submission %s", submission_id
                )
                (
                    session.query(EtimsSubmission)
                    .filter(
                        EtimsSubmission.id == submission_id,
                        EtimsSubmission.status == "pending",
                    )
                    .update(
                        {
                            EtimsSubmission.status: "retry_scheduled",
                            EtimsSubmission.last_error: (
                                f"Local eTIMS queue unavailable: {exc}"
                            ),
                            EtimsSubmission.next_retry_at: now
                            + timedelta(seconds=30),
                        },
                        synchronize_session=False,
                    )
                )
                session.commit()
        return queued
    finally:
        if owns_session:
            session.close()


async def process_submission(submission_id: str) -> str:
    """Process one queued submission without blocking invoice operations."""
    db = SessionLocal()
    submission_uuid = uuid.UUID(submission_id)
    try:
        submission = (
            db.query(EtimsSubmission)
            .filter(EtimsSubmission.id == submission_uuid)
            .first()
        )
        if submission is None:
            return "missing"
        if submission.status in {"certified", "submitted", "stale"}:
            return submission.status
        now = datetime.utcnow()
        if (
            submission.status == "retry_scheduled"
            and submission.next_retry_at
            and submission.next_retry_at > now
        ):
            return submission.status
        if submission.status not in {"pending", "retry_scheduled"}:
            return submission.status

        config = get_configuration(db, submission.owner_id)
        if not configuration_is_ready(config):
            submission.status = "not_configured"
            submission.last_error = (
                "eTIMS is disabled, incomplete or not verified for this business."
            )
            db.add(submission)
            db.commit()
            return submission.status

        invoice = (
            db.query(Invoice)
            .filter(
                Invoice.id == submission.invoice_id,
                Invoice.owner_id == submission.owner_id,
            )
            .first()
        )
        if invoice is None:
            submission.status = "failed"
            submission.last_error = "Invoice no longer exists."
            db.add(submission)
            db.commit()
            return submission.status

        # Atomically claim the record. If another worker already claimed it,
        # this update affects zero rows and no duplicate KRA sale is sent.
        claimed = (
            db.query(EtimsSubmission)
            .filter(
                EtimsSubmission.id == submission_uuid,
                EtimsSubmission.status.in_(("pending", "retry_scheduled")),
                or_(
                    EtimsSubmission.next_retry_at.is_(None),
                    EtimsSubmission.next_retry_at <= now,
                ),
            )
            .update(
                {
                    EtimsSubmission.status: "submitting",
                    EtimsSubmission.attempts: EtimsSubmission.attempts + 1,
                    EtimsSubmission.submitted_at: now,
                    EtimsSubmission.last_error: None,
                },
                synchronize_session=False,
            )
        )
        db.commit()
        if not claimed:
            db.expire_all()
            current = (
                db.query(EtimsSubmission)
                .filter(EtimsSubmission.id == submission_uuid)
                .first()
            )
            return current.status if current is not None else "missing"
        db.expire_all()
        submission = (
            db.query(EtimsSubmission)
            .filter(EtimsSubmission.id == submission_uuid)
            .first()
        )
        if submission is None:
            return "missing"

        try:
            result = await EtimsService.submit_sales(
                config,
                invoice,
                int(submission.kra_invoice_number or 1),
            )
        except EtimsTransportError as exc:
            submission.last_error = str(exc)
            config.last_error = str(exc)
            config.last_checked_at = datetime.utcnow()
            if submission.attempts >= settings.etims_max_attempts:
                submission.status = "failed"
                db.add(config)
                db.add(submission)
                db.commit()
                return submission.status
            submission.status = "retry_scheduled"
            submission.next_retry_at = _retry_delay(submission.attempts)
            db.add(config)
            db.add(submission)
            db.commit()
            return submission.status
        except (EtimsRejectedError, EtimsValidationError, EtimsError) as exc:
            submission.status = "failed"
            submission.last_error = str(exc)
            config.last_error = str(exc)
            config.last_checked_at = datetime.utcnow()
            db.add(config)
            db.add(submission)
            db.commit()
            return submission.status
        except Exception as exc:
            logger.exception("Unexpected eTIMS submission error for %s", submission_id)
            submission.status = "failed"
            submission.last_error = f"Unexpected eTIMS error: {str(exc)[:300]}"
            config.last_error = submission.last_error
            config.last_checked_at = datetime.utcnow()
            db.add(config)
            db.add(submission)
            db.commit()
            return submission.status

        result_status = str(result.get("status") or "submitted").lower()
        submission.status = (
            result_status if result_status in {"certified", "submitted"} else "submitted"
        )
        submission.signature = result.get("signature")
        submission.control_unit_number = result.get("control_unit_number")
        submission.kra_receipt_number = result.get("receipt_number")
        submission.internal_data = result.get("internal_data")
        submission.qr_code = result.get("qr_code")
        submission.last_error = (
            None
            if submission.status == "certified"
            else (
                "KRA accepted the sale but did not return every fiscal receipt "
                "field. The invoice is not shown as certified."
            )
        )
        submission.next_retry_at = None
        submission.request_payload = json.dumps(
            result.get("request_payload"), default=str
        )
        submission.response_payload = json.dumps(
            result.get("raw_response"), default=str
        )
        if submission.status == "certified":
            submission.certified_at = datetime.utcnow()
            invoice.etims_status = "certified"
            invoice.etims_signature = submission.signature
            invoice.etims_cu_number = submission.control_unit_number
            invoice.etims_qr_code = submission.qr_code
            db.add(invoice)
        else:
            # Accepted but not yet accompanied by every required certification
            # field. Never label this KRA-certified.
            invoice.etims_status = "submitted"
            db.add(invoice)

        config.last_error = None
        config.last_checked_at = datetime.utcnow()
        db.add(config)
        db.add(submission)
        db.commit()
        return submission.status
    finally:
        db.close()

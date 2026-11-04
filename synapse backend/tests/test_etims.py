import os
import socket
import sys
import tempfile
import unittest
from datetime import datetime
from types import SimpleNamespace
from unittest.mock import AsyncMock, patch
from uuid import uuid4

os.environ.setdefault("SECRET_KEY", "test-secret-key-for-etims")
os.environ.setdefault("DATABASE_URL", "sqlite:///:memory:")

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from sqlalchemy import create_engine, inspect, text
from sqlalchemy.orm import Session, sessionmaker

from app.core.database import Base, _ensure_etims_columns
from app.models.models import (
    EtimsConfiguration,
    EtimsSubmission,
    Invoice,
    InvoiceItem,
    User,
)
from app.services.etims import (
    EtimsRejectedError,
    EtimsService,
    EtimsTransportError,
    EtimsValidationError,
    build_sales_payload,
    configured_base_url,
    validate_vscu_base_url,
)
from app.services.etims_integration import (
    enqueue_invoice_submission,
    get_configuration,
    process_submission,
    requeue_due_submissions,
)
from app.services.etims_scan import extract_etims_details
from app.services.etims_secrets import decrypt_secret, encrypt_secret, redact_secrets


def make_config(**overrides):
    values = {
        "kra_pin": "P051234567X",
        "branch_id": "00",
        "device_serial": "KRA-DEV-001",
        "environment": "sandbox",
        "integration_method": "OSCU",
        "default_tax_type": "D",
        "enabled": True,
        "connection_state": "VERIFIED",
        "taxpayer_name": "Acme Traders",
        "branch_name": "Head Office",
        "sdc_id": "SDC001",
        "api_base_url": None,
        "cmc_key_encrypted": encrypt_secret("cmc-secret"),
        "sign_key_encrypted": None,
        "intrl_key_encrypted": None,
    }
    values.update(overrides)
    return SimpleNamespace(**values)


def make_invoice(**overrides):
    values = {
        "id": uuid4(),
        "invoice_number": "INV-1001",
        "created_at": datetime(2026, 11, 4, 12, 30, 45),
        "status": "sent",
        "client_name": "Buyer Ltd",
        "client_phone": "+254700000000",
        "client_kra_pin": "A123456789Z",
        "business_name": "Acme Traders",
        "business_address": "Nairobi",
        "notes": "Thank you",
        "subtotal": 1000.0,
        "tax_rate": 16.0,
        "tax_amount": 160.0,
        "total": 1160.0,
        "items": [
            SimpleNamespace(
                description="Consulting",
                quantity=2,
                unit_price=500.0,
                kra_item_code="KE1NTXU0000001",
                kra_item_class_code="5059690800",
                kra_unit_code="U",
            )
        ],
    }
    values.update(overrides)
    return SimpleNamespace(**values)


class FakeResponse:
    def __init__(self, status_code=200, data=None):
        self.status_code = status_code
        self._data = data if data is not None else {}
        self.text = str(self._data)

    def json(self):
        return self._data


class FakeClient:
    def __init__(self, response):
        self.response = response
        self.calls = []

    async def __aenter__(self):
        return self

    async def __aexit__(self, exc_type, exc, tb):
        return False

    async def post(self, url, json=None, headers=None):
        self.calls.append({"url": url, "json": json, "headers": headers or {}})
        return self.response


class ScanParserTests(unittest.TestCase):
    def test_valid_key_value_document(self):
        result = extract_etims_details(
            "KRA PIN: P051234567X\nBranch ID: 00\n"
            "Device Serial: KRA-DEV-001\nTaxpayer Name: Acme Traders"
        )
        self.assertEqual(result["fields"]["kra_pin"], "P051234567X")
        self.assertEqual(result["fields"]["branch_id"], "00")
        self.assertEqual(result["fields"]["device_serial"], "KRA-DEV-001")
        self.assertEqual(result["fields"]["taxpayer_name"], "Acme Traders")
        self.assertFalse(result["invoice_qr_detected"])

    def test_partial_scan_warns_without_inventing(self):
        result = extract_etims_details("PIN: P051234567X")
        self.assertEqual(result["fields"], {"kra_pin": "P051234567X"})
        self.assertTrue(any("Not found" in warning for warning in result["warnings"]))

    def test_json_scan(self):
        result = extract_etims_details(
            '{"tin":"P051234567X","bhfId":"01","dvcSrlNo":"DEV-22"}'
        )
        self.assertEqual(result["fields"]["kra_pin"], "P051234567X")
        self.assertEqual(result["fields"]["branch_id"], "01")
        self.assertEqual(result["fields"]["device_serial"], "DEV-22")

    def test_scan_preserves_long_serial_and_alphanumeric_sdc_id(self):
        serial = "D" * 80
        result = extract_etims_details(
            f'{{"tin":"P051234567X","bhfId":"00",'
            f'"dvcSrlNo":"{serial}","sdcId":"CU0100000005"}}'
        )
        self.assertEqual(result["fields"]["device_serial"], serial)
        self.assertEqual(result["fields"]["sdc_id"], "CU0100000005")

    def test_common_ocr_branch_label_alias(self):
        result = extract_etims_details(
            "PIN: P051234567X\nBhfld: 00\nDevice SN: CU0100000005"
        )
        self.assertEqual(result["fields"]["branch_id"], "00")

    def test_kra_invoice_qr_is_not_registration_data(self):
        result = extract_etims_details(
            "04112026#123045#CU123#RCPT44#INTERNAL#SIGNATURE"
        )
        self.assertTrue(result["invoice_qr_detected"])
        self.assertEqual(result["fields"], {})
        self.assertIn("does not contain eTIMS device registration", result["warnings"][0])

    def test_invalid_pin_is_rejected(self):
        result = extract_etims_details("KRA PIN: P05123456X")
        self.assertNotIn("kra_pin", result["fields"])
        self.assertTrue(any("expected format" in warning for warning in result["warnings"]))

    def test_arbitrary_text_returns_warning(self):
        result = extract_etims_details("Welcome to our office. No tax fields here.")
        self.assertEqual(result["fields"], {})
        self.assertTrue(result["warnings"])


class SecurityTests(unittest.TestCase):
    def test_vscu_rejects_public_urls(self):
        with patch(
            "app.services.etims.socket.getaddrinfo",
            return_value=[
                (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("8.8.8.8", 443))
            ],
        ):
            with self.assertRaises(EtimsValidationError):
                validate_vscu_base_url("https://etims.example.com")

    def test_vscu_rejects_unresolved_hostname(self):
        with patch(
            "app.services.etims.socket.getaddrinfo",
            side_effect=socket.gaierror("not found"),
        ):
            with self.assertRaises(EtimsValidationError):
                validate_vscu_base_url("http://missing-device.local:8088")

    def test_vscu_rejects_cloud_metadata_ip(self):
        with self.assertRaises(EtimsValidationError):
            validate_vscu_base_url("http://169.254.169.254")

    def test_vscu_accepts_localhost_and_private_ips(self):
        self.assertEqual(validate_vscu_base_url("http://127.0.0.1:8088"), "http://127.0.0.1:8088")
        self.assertEqual(validate_vscu_base_url("http://192.168.1.20:8088"), "http://192.168.1.20:8088")

    def test_vscu_hostname_must_resolve_only_to_private_ips(self):
        with patch(
            "app.services.etims.socket.getaddrinfo",
            return_value=[
                (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("192.168.1.9", 8088)),
                (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("10.0.0.4", 8088)),
            ],
        ):
            self.assertEqual(
                validate_vscu_base_url("http://vscu.local:8088"),
                "http://vscu.local:8088",
            )
        with patch(
            "app.services.etims.socket.getaddrinfo",
            return_value=[
                (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("192.168.1.9", 8088)),
                (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("8.8.8.8", 8088)),
            ],
        ):
            with self.assertRaises(EtimsValidationError):
                validate_vscu_base_url("http://mixed.example:8088")

    def test_oscu_ignores_user_supplied_public_endpoint(self):
        config = make_config(
            integration_method="OSCU",
            environment="production",
            api_base_url="https://attacker.example/steal",
        )
        self.assertEqual(configured_base_url(config), "https://etims-api.kra.go.ke/etims-api")

    def test_credentials_encrypt_and_redact(self):
        encrypted = encrypt_secret("top-secret")
        self.assertNotEqual(encrypted, "top-secret")
        self.assertEqual(decrypt_secret(encrypted), "top-secret")
        redacted = redact_secrets({"cmcKey": "secret", "nested": {"rcptSign": "sig"}})
        self.assertEqual(redacted["cmcKey"], "***REDACTED***")
        self.assertEqual(redacted["nested"]["rcptSign"], "***REDACTED***")


class PayloadTests(unittest.TestCase):
    def test_oscu_payload_has_buyer_pin_receipt_date_and_secret(self):
        payload = build_sales_payload(make_invoice(), make_config(), 7)
        self.assertEqual(payload["custTin"], "A123456789Z")
        self.assertEqual(payload["receipt"]["custTin"], "A123456789Z")
        self.assertEqual(payload["receipt"]["rcptPbctDt"], "20261104153045")
        self.assertEqual(payload["cmcKey"], "cmc-secret")
        self.assertEqual(payload["taxTyCd"] if "taxTyCd" in payload else payload["itemList"][0]["taxTyCd"], "B")
        self.assertEqual(payload["itemList"][0]["itemCd"], "KE1NTXU0000001")
        self.assertEqual(payload["itemList"][0]["itemClsCd"], "5059690800")
        self.assertEqual(payload["itemList"][0]["prc"], 580.0)
        self.assertEqual(payload["itemList"][0]["splyAmt"], 1160.0)
        self.assertEqual(payload["itemList"][0]["taxblAmt"], 1160.0)
        self.assertEqual(payload["itemList"][0]["taxAmt"], 160.0)
        self.assertEqual(payload["itemList"][0]["totAmt"], 1160.0)
        self.assertEqual(payload["taxRtB"], 16.0)
        self.assertEqual(payload["totTaxblAmt"], 1160.0)
        self.assertEqual(payload["totTaxAmt"], 160.0)
        self.assertEqual(payload["totAmt"], 1160.0)

    def test_vscu_payload_does_not_include_remote_key(self):
        payload = build_sales_payload(
            make_invoice(), make_config(integration_method="VSCU"), 8
        )
        self.assertNotIn("cmcKey", payload)

    def test_unsupported_tax_rate_is_rejected(self):
        with self.assertRaises(EtimsValidationError):
            build_sales_payload(make_invoice(tax_rate=12.0), make_config(), 9)

    def test_mismatched_total_is_rejected(self):
        with self.assertRaises(EtimsValidationError):
            build_sales_payload(make_invoice(total=900.0), make_config(), 10)

    def test_invalid_buyer_pin_is_rejected(self):
        with self.assertRaises(EtimsValidationError):
            build_sales_payload(make_invoice(client_kra_pin="INVALID"), make_config(), 11)

    def test_missing_registered_item_metadata_is_rejected(self):
        invoice = make_invoice(
            items=[
                SimpleNamespace(
                    description="Consulting",
                    quantity=1,
                    unit_price=1000.0,
                    kra_item_code=None,
                    kra_item_class_code=None,
                    kra_unit_code=None,
                )
            ]
        )
        with self.assertRaisesRegex(EtimsValidationError, "KRA item code"):
            build_sales_payload(invoice, make_config(), 11)

    def test_invalid_item_classification_is_rejected(self):
        invoice = make_invoice(
            items=[
                SimpleNamespace(
                    description="Consulting",
                    quantity=1,
                    unit_price=1000.0,
                    kra_item_code="KE1NTXU0000001",
                    kra_item_class_code="not-a-class",
                    kra_unit_code="U",
                )
            ]
        )
        with self.assertRaisesRegex(EtimsValidationError, "classification"):
            build_sales_payload(invoice, make_config(), 11)


class ResponseTests(unittest.IsolatedAsyncioTestCase):
    async def test_certified_response_requires_all_fields(self):
        response = FakeResponse(
            200,
            {
                "resultCd": "000",
                "resultMsg": "Success",
                "data": {
                    "curRcptNo": "77",
                    "intrlData": "INTERNAL",
                    "rcptSign": "SIGNATURE",
                    "sdcDateTime": "20261104144530",
                    "sdcId": "SDC001",
                },
            },
        )
        client = FakeClient(response)
        with patch("app.services.etims.httpx.AsyncClient", return_value=client):
            result = await EtimsService.submit_sales(make_config(), make_invoice(), 12)
        self.assertEqual(result["status"], "certified")
        self.assertEqual(
            result["qr_code"],
            "04112026#144530#SDC001#77#INTERNAL#SIGNATURE",
        )
        self.assertEqual(client.calls[0]["url"], "https://etims-api-sbx.kra.go.ke/etims-api/saveTrnsSalesOsdc")
        self.assertEqual(client.calls[0]["headers"]["cmcKey"], "cmc-secret")
        self.assertNotIn("Authorization", client.calls[0]["headers"])

    async def test_acknowledgement_without_signature_is_not_certified(self):
        response = FakeResponse(200, {"resultCd": "000", "data": {"curRcptNo": "77"}})
        client = FakeClient(response)
        with patch("app.services.etims.httpx.AsyncClient", return_value=client):
            result = await EtimsService.submit_sales(make_config(), make_invoice(), 13)
        self.assertEqual(result["status"], "submitted")
        self.assertIsNone(result["qr_code"])

    async def test_vscu_signed_publication_timestamp_certifies_sale(self):
        response = FakeResponse(
            200,
            {
                "resultCd": "000",
                "resultMsg": "Success",
                "data": {
                    "rcptNo": 88,
                    "intrlData": "VSCUINTERNAL",
                    "rcptSign": "VSCUSIGNATURE",
                    "totRcptNo": 99,
                    "VSCURcptPbctDate": "20261104145559",
                    "sdcId": "CU0100000005",
                    "mrcNo": "WIS01006230",
                },
            },
        )
        client = FakeClient(response)
        with patch("app.services.etims.httpx.AsyncClient", return_value=client):
            result = await EtimsService.submit_sales(
                make_config(integration_method="VSCU"), make_invoice(), 16
            )
        self.assertEqual(result["status"], "certified")
        self.assertEqual(
            result["qr_code"],
            "04112026#145559#CU0100000005#88#VSCUINTERNAL#VSCUSIGNATURE",
        )
        self.assertEqual(client.calls[0]["url"], "http://127.0.0.1:8088/trnsSales/saveSales")

    async def test_kra_rejection_is_not_retryable(self):
        response = FakeResponse(200, {"resultCd": "400", "resultMsg": "Bad tax code"})
        client = FakeClient(response)
        with patch("app.services.etims.httpx.AsyncClient", return_value=client):
            with self.assertRaises(EtimsRejectedError):
                await EtimsService.submit_sales(make_config(), make_invoice(), 14)

    async def test_http_500_is_transport_error(self):
        response = FakeResponse(500, {"error": "down"})
        client = FakeClient(response)
        with patch("app.services.etims.httpx.AsyncClient", return_value=client):
            with self.assertRaises(EtimsTransportError):
                await EtimsService.submit_sales(make_config(), make_invoice(), 15)

    async def test_oscu_initialization_returns_credentials(self):
        response = FakeResponse(
            200,
            {
                "resultCd": "000",
                "data": {
                    "cmcKey": "new-key",
                    "sdcId": "SDC999",
                    "mrcNo": "MRC1",
                    "taxprNm": "Acme Traders",
                },
            },
        )
        client = FakeClient(response)
        with patch("app.services.etims.httpx.AsyncClient", return_value=client):
            result = await EtimsService.verify(make_config(cmc_key_encrypted=None))
        self.assertEqual(result["credentials"]["cmc_key"], "new-key")
        self.assertEqual(result["identity"]["sdc_id"], "SDC999")
        self.assertEqual(client.calls[0]["url"], "https://etims-api-sbx.kra.go.ke/etims-api/selectInitOsdcInfo")
        self.assertNotIn("cmcKey", client.calls[0]["json"])

    async def test_oscu_existing_key_verifies_without_reinitializing(self):
        response = FakeResponse(
            200,
            {
                "resultCd": "000",
                "data": {"bhfList": [{"bhfId": "00", "bhfNm": "HQ"}]},
            },
        )
        client = FakeClient(response)
        with patch("app.services.etims.httpx.AsyncClient", return_value=client):
            result = await EtimsService.verify(make_config())
        self.assertEqual(result["credentials"], {})
        self.assertEqual(client.calls[0]["url"], "https://etims-api-sbx.kra.go.ke/etims-api/selectBhfList")
        self.assertEqual(client.calls[0]["headers"]["cmcKey"], "cmc-secret")
        request_body = client.calls[0]["json"]
        self.assertEqual(request_body["tin"], "P051234567X")
        self.assertEqual(request_body["bhfId"], "00")
        self.assertEqual(request_body["cmcKey"], "cmc-secret")
        self.assertRegex(request_body["lastReqDt"], r"^[0-9]{14}$")
        self.assertEqual(result["identity"]["branch_name"], "HQ")


class SubmissionWorkerTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.engine = create_engine("sqlite:///:memory:")
        Base.metadata.create_all(self.engine)
        self.Session = sessionmaker(bind=self.engine)
        db = self.Session()
        user = User(
            email="worker@example.com",
            username="worker",
            password_hash="x",
        )
        db.add(user)
        db.flush()
        config = EtimsConfiguration(
            owner_id=user.id,
            enabled=True,
            environment="sandbox",
            integration_method="OSCU",
            connection_state="VERIFIED",
            kra_pin="P051234567X",
            branch_id="00",
            device_serial="KRA-DEV-001",
            default_tax_type="D",
            cmc_key_encrypted=encrypt_secret("cmc-secret"),
            next_invoice_number=2,
        )
        invoice = Invoice(
            owner_id=user.id,
            client_name="Buyer Ltd",
            invoice_number="INV-1001",
            status="sent",
            created_at=datetime(2026, 11, 4, 12, 30, 45),
            subtotal=1000.0,
            tax_rate=16.0,
            tax_amount=160.0,
            total=1160.0,
            public_id=str(uuid4()),
        )
        db.add_all([config, invoice])
        db.flush()
        db.add(
            InvoiceItem(
                invoice_id=invoice.id,
                description="Consulting",
                quantity=2,
                unit_price=500.0,
                kra_item_code="KE1NTXU0000001",
                kra_item_class_code="5059690800",
                kra_unit_code="U",
            )
        )
        submission = EtimsSubmission(
            invoice_id=invoice.id,
            owner_id=user.id,
            status="pending",
            trader_invoice_number=invoice.invoice_number,
            kra_invoice_number=1,
            next_retry_at=datetime(2020, 1, 1),
        )
        db.add(submission)
        db.commit()
        self.invoice_id = invoice.id
        self.submission_uuid = submission.id
        self.submission_id = str(submission.id)
        db.close()

    def tearDown(self):
        self.engine.dispose()

    async def test_transport_failure_schedules_retry_without_raising(self):
        with patch("app.services.etims_integration.SessionLocal", self.Session):
            with patch(
                "app.services.etims_integration.EtimsService.submit_sales",
                new=AsyncMock(side_effect=EtimsTransportError("KRA unavailable")),
            ):
                result = await process_submission(self.submission_id)
        self.assertEqual(result, "retry_scheduled")
        with self.Session() as db:
            submission = db.get(EtimsSubmission, self.submission_uuid)
            self.assertEqual(submission.attempts, 1)
            self.assertIsNotNone(submission.next_retry_at)
            self.assertEqual(submission.status, "retry_scheduled")

    async def test_future_retry_is_not_submitted_early(self):
        with self.Session() as db:
            submission = db.get(EtimsSubmission, self.submission_uuid)
            submission.status = "retry_scheduled"
            submission.next_retry_at = datetime(2099, 1, 1)
            db.commit()
        send = AsyncMock()
        with patch("app.services.etims_integration.SessionLocal", self.Session):
            with patch(
                "app.services.etims_integration.EtimsService.submit_sales",
                new=send,
            ):
                result = await process_submission(self.submission_id)
        self.assertEqual(result, "retry_scheduled")
        send.assert_not_awaited()

    async def test_success_updates_only_the_owned_invoice(self):
        response = {
            "status": "certified",
            "signature": "SIG",
            "control_unit_number": "CU0100000005",
            "receipt_number": "42",
            "internal_data": "INTERNAL",
            "qr_code": "04112026#144530#CU0100000005#42#INTERNAL#SIG",
            "request_payload": {},
            "raw_response": {},
        }
        with patch("app.services.etims_integration.SessionLocal", self.Session):
            with patch(
                "app.services.etims_integration.EtimsService.submit_sales",
                new=AsyncMock(return_value=response),
            ):
                result = await process_submission(self.submission_id)
        self.assertEqual(result, "certified")
        with self.Session() as db:
            invoice = db.get(Invoice, self.invoice_id)
            submission = db.get(EtimsSubmission, self.submission_uuid)
            self.assertEqual(invoice.etims_status, "certified")
            self.assertEqual(invoice.etims_signature, "SIG")
            self.assertEqual(submission.status, "certified")
            self.assertEqual(submission.kra_receipt_number, "42")

    def test_due_retry_is_requeued(self):
        with self.Session() as db:
            submission = db.get(EtimsSubmission, self.submission_uuid)
            submission.status = "retry_scheduled"
            submission.next_retry_at = datetime(2020, 1, 1)
            db.commit()
        with patch(
            "app.services.etims_integration._queue_task"
        ) as queue_task:
            with patch("app.services.etims_integration.SessionLocal", self.Session):
                count = requeue_due_submissions()
        self.assertEqual(count, 1)
        queue_task.assert_called_once_with(
            {"submission_id": self.submission_id}
        )
        with self.Session() as db:
            submission = db.get(EtimsSubmission, self.submission_uuid)
            self.assertEqual(submission.status, "pending")

    def test_queue_outage_does_not_break_invoice_enqueue(self):
        with self.Session() as db:
            invoice = db.get(Invoice, self.invoice_id)
            submission = db.get(EtimsSubmission, self.submission_uuid)
            db.delete(submission)
            db.commit()
            db.refresh(invoice)
            with patch(
                "app.services.etims_integration._queue_task",
                side_effect=RuntimeError("queue unavailable"),
            ):
                queued = enqueue_invoice_submission(db, invoice, force=True)
            db.refresh(queued)
            self.assertEqual(queued.status, "retry_scheduled")
            self.assertIn("queue unavailable", queued.last_error)


class BusinessIsolationAndMigrationTests(unittest.TestCase):
    def setUp(self):
        self.engine = create_engine("sqlite:///:memory:")
        Base.metadata.create_all(self.engine)
        self.db = Session(self.engine)
        self.user_a = User(email="a@example.com", username="a", password_hash="x")
        self.user_b = User(email="b@example.com", username="b", password_hash="x")
        self.db.add_all([self.user_a, self.user_b])
        self.db.commit()
        self.db.refresh(self.user_a)
        self.db.refresh(self.user_b)
        self.db.add_all(
            [
                EtimsConfiguration(owner_id=self.user_a.id, kra_pin="P051234567X"),
                EtimsConfiguration(owner_id=self.user_b.id, kra_pin="P059999999Y"),
            ]
        )
        self.db.commit()

    def tearDown(self):
        self.db.close()
        self.engine.dispose()

    def test_configuration_lookup_is_per_business(self):
        config_a = get_configuration(self.db, self.user_a.id)
        config_b = get_configuration(self.db, self.user_b.id)
        self.assertEqual(config_a.kra_pin, "P051234567X")
        self.assertEqual(config_b.kra_pin, "P059999999Y")
        self.assertNotEqual(config_a.id, config_b.id)

    def test_additive_startup_migration(self):
        with tempfile.NamedTemporaryFile(suffix=".db", delete=False) as handle:
            path = handle.name
        try:
            old_engine = create_engine(f"sqlite:///{path}")
            with old_engine.begin() as connection:
                connection.execute(
                    text(
                        "CREATE TABLE etims_configurations "
                        "(id VARCHAR(36) PRIMARY KEY, owner_id VARCHAR(36))"
                    )
                )
            _ensure_etims_columns(old_engine)
            columns = {column["name"] for column in inspect(old_engine).get_columns("etims_configurations")}
            self.assertIn("integration_method", columns)
            self.assertIn("connection_state", columns)
            self.assertIn("cmc_key_encrypted", columns)
            self.assertIn("last_verified_at", columns)
            old_engine.dispose()
        finally:
            if os.path.exists(path):
                os.remove(path)


if __name__ == "__main__":
    unittest.main()

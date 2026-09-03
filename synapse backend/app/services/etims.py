import httpx
import json
import asyncio
from datetime import datetime
from typing import Dict, Any, Optional, List
import os

# KRA eTIMS Sandbox Base URL
ETIMS_SBX_URL = "https://etims-sbx.kra.go.ke/api/vscu"

class EtimsService:
    @staticmethod
    async def initialize_device(kra_pin: str, branch_id: str) -> Dict[str, Any]:
        """
        Initializes the VSCU device with KRA.
        Returns the VSCU Registration details.
        """
        url = f"{ETIMS_SBX_URL}/init"
        payload = {
            "tin": kra_pin,
            "bhid": branch_id,
            "dvcSrlNo": f"SYNAPSE-{kra_pin[:4]}-{(os.urandom(4).hex())}"
        }
        
        try:
            async with httpx.AsyncClient() as client:
                response = await client.post(url, json=payload, timeout=15.0)
                if response.status_code == 200:
                    data = response.json()
                    # Expecting 'vscuKey' or similar in the response
                    return {
                        "status": "SUCCESS",
                        "device_sn": payload["dvcSrlNo"],
                        "vscu_key": data.get("vscuKey"),
                        "raw_response": data
                    }
                return {"status": "FAILED", "error": response.text}
        except Exception as e:
            return {"status": "ERROR", "error": str(e)}

    @staticmethod
    async def sign_invoice(invoice_data: Dict[str, Any], vscu_key: str) -> Dict[str, Any]:
        """
        Sends the invoice data to KRA for signing.
        """
        url = f"{ETIMS_SBX_URL}/sales"
        headers = {"x-vscu-key": vscu_key}
        
        # Mapping Synthesis Project model to KRA VSCU JSON Schema
        payload = {
            "trDate": datetime.now().strftime("%Y%m%d%H%M%S"),
            "invNo": invoice_data.get("invoice_number"),
            "custPin": invoice_data.get("client_pin", ""), # Optional
            "custNm": invoice_data.get("client_name"),
            "totAmt": invoice_data.get("total"),
            "taxAmt": invoice_data.get("tax_amount"),
            "itemList": [
                {
                    "itemNm": item.get("description"),
                    "qty": item.get("quantity"),
                    "prc": item.get("price"),
                    "amt": item.get("quantity") * item.get("price")
                } for item in invoice_data.get("items", [])
            ]
        }

        try:
            async with httpx.AsyncClient() as client:
                response = await client.post(url, json=payload, headers=headers, timeout=15.0)
                if response.status_code == 200:
                    data = response.json()
                    # KRA returns a signature and a Control Unit number
                    return {
                        "status": "SUCCESS",
                        "signature": data.get("rcptSgn"),
                        "cu_number": data.get("cuNo"),
                        "qr_code": data.get("qrCode"),
                        "signed_at": datetime.utcnow().isoformat()
                    }
                return {"status": "FAILED", "error": response.text}
        except Exception as e:
            return {"status": "ERROR", "error": str(e)}
    @staticmethod
    async def get_registration_status(kra_pin: str) -> Dict[str, Any]:
        """
        Mocks a call to KRA to check if a PIN is already registered for eTIMS.
        In a real scenario, this would call a KRA endpoint.
        """
        # Simulate network delay
        await asyncio.sleep(0.5)
        
        # Mock logic: certain PINs could be "pre-registered" for demo purposes
        # For now, let's just return a standard "not registered" if no local key exists
        return {
            "status": "SUCCESS",
            "is_registered": False,
            "kra_pin": kra_pin,
            "message": "PIN is valid but not yet initialized for this app."
        }

    @staticmethod
    async def fetch_external_invoices(kra_pin: str) -> List[Dict[str, Any]]:
        """
        Mocks fetching existing invoices for a PIN from eTIMS.
        This simulates the "invoices will be detected" part of the user request.
        """
        # Mocking some data that might be "detected" from KRA
        return [
            {
                "invoice_number": "KRA-DET-001",
                "client_name": "Demo Client A",
                "total": 1500.0,
                "date": datetime.now().isoformat(),
                "status": "synchronized"
            },
            {
                "invoice_number": "KRA-DET-002",
                "client_name": "Demo Client B",
                "total": 2750.0,
                "date": datetime.now().isoformat(),
                "status": "synchronized"
            }
        ]

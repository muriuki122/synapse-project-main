import json
import re
from datetime import date
from typing import List, Optional

from fastapi import APIRouter, Body, HTTPException
from openai import OpenAI
from pydantic import BaseModel

from app.core.config import settings

router = APIRouter(
    prefix="/ai",
    tags=["ai"],
)

_selected_model = None
_client = None


def _get_client() -> Optional[OpenAI]:
    """Return a cached OpenAI-compatible client for the configured provider.

    Building the client once (instead of on every request) avoids repeated
    setup work and makes AI autofill feel snappier.
    """
    global _selected_model, _client
    if _client is not None:
        return _client
    if settings.deepseek_api_key:
        _selected_model = settings.deepseek_model
        _client = OpenAI(
            api_key=settings.deepseek_api_key,
            base_url=settings.deepseek_base_url,
        )
    elif settings.openai_api_key:
        _selected_model = settings.openai_model
        _client = OpenAI(
            api_key=settings.openai_api_key,
            base_url=settings.openai_base_url or "https://api.openai.com/v1",
        )
    return _client


class ParseRequest(BaseModel):
    text: str


class ParsedItem(BaseModel):
    description: str
    quantity: float
    price: float


class ParsedInvoice(BaseModel):
    client_name: Optional[str] = None
    client_email: Optional[str] = None
    client_phone: Optional[str] = None
    client_address: Optional[str] = None
    business_name: Optional[str] = None
    business_email: Optional[str] = None
    business_phone: Optional[str] = None
    business_address: Optional[str] = None
    total_amount: Optional[float] = None
    currency: Optional[str] = "KES"
    due_date: Optional[str] = None
    notes: Optional[str] = None
    items: List[ParsedItem] = []


def _extract_json_object(raw: str) -> dict:
    """Pull a JSON object out of a model reply."""
    if not raw or not raw.strip():
        raise ValueError("The AI returned an empty response.")

    cleaned = raw.strip()
    fenced = re.search(
        r"```(?:json)?\s*(.*?)```", cleaned, re.DOTALL | re.IGNORECASE
    )
    if fenced:
        cleaned = fenced.group(1).strip()

    start = cleaned.find("{")
    end = cleaned.rfind("}")
    if start == -1 or end <= start:
        raise ValueError("The AI response did not contain a JSON object.")
    cleaned = cleaned[start:end + 1]

    return json.loads(cleaned)


@router.post("/parse-invoice", response_model=ParsedInvoice)
async def parse_invoice(request: ParseRequest = Body(...)):
    client = _get_client()
    if client is None:
        raise HTTPException(
            status_code=500,
            detail=(
                "AI is not configured. Set DEEPSEEK_API_KEY (or OPENAI_API_KEY) "
                "in the backend .env file and restart the server."
            ),
        )

    prompt = f"""
You are an intelligent data extraction assistant for an invoice app.
Extract structured invoice information from informal text that may contain
typos or a Swahili/English mix (e.g. "Ksh" for currency, "To/From" logic).

Text:
"{request.text}"

Today's date is {date.today().isoformat()} - use this exact date as the
reference when the text says payment is due in relative terms.

Extraction rules:
- "To [Name]" / "Kwa [Name]" usually indicates the client_name.
- "From [Name]" / "Kutoka [Name]" usually indicates the business_name (sender).
- Associate an email, phone number or address with whichever name/person it
  appears next to, and put it in the correct client_* or business_* field.
- "Ksh", "KES" or "Amount" indicates total_amount and currency KES.
- If the text mentions when payment is due (for example "due in 7 days",
  "net 30", "due 30/09/2026", "pay by next week"), return due_date as an ISO
  date string "YYYY-MM-DD" (e.g. "2026-10-04"). If nothing is mentioned,
  return null.
- Put any extra information (delivery terms, payment instructions, thank-you
  messages, "delivery was free", etc.) into notes as one short sentence.
- For line items use numeric quantity and price values (never strings).
  "N pieces/units for Ksh Y" usually means N items whose total is Y, so price
  should be Y divided by N.
- If only a total is given, return a single item with description
  "Service/Goods", quantity 1 and price equal to the total.
- Normalise the currency to its 3-letter code (e.g. Ksh -> KES).

Return ONLY raw JSON with exactly these keys:
client_name, client_email, client_phone, client_address, business_name,
business_email, business_phone, business_address, total_amount, currency,
due_date, notes, items.
items is a list of objects with keys: description, quantity, price.
Use null for any field that is not mentioned - do not invent values.
"""

    try:
        completion = client.chat.completions.create(
            model=_selected_model or settings.deepseek_model,
            messages=[
                {
                    "role": "system",
                    "content": (
                        "You are a helpful assistant that extracts JSON data "
                        "from text."
                    ),
                },
                {"role": "user", "content": prompt},
            ],
            response_format={"type": "json_object"},
            temperature=0,
            max_tokens=1500,
        )
    except Exception as e:
        raise HTTPException(
            status_code=502,
            detail=_ai_error_message(e),
        ) from e

    raw_text = completion.choices[0].message.content or ""
    print(f"AI Raw Response: {raw_text}")

    try:
        data = _extract_json_object(raw_text)
        parsed = ParsedInvoice.model_validate(data)
    except Exception as e:
        print(f"AI Parsing Error: {e}")
        raise HTTPException(
            status_code=502,
            detail=(
                "The AI returned a response that could not be read. "
                f"Please try again. ({e})"
            ),
        ) from e

    # Normalise currency like Ksh/ksh/USD $ to the 3-letter code.
    if parsed.currency:
        code = parsed.currency.strip().upper()
        if code in ("KSH", "KSHS", "KES"):
            code = "KES"
        if code in ("USD", "DOLLAR", "US$"):
            code = "USD"
        parsed.currency = code

    return parsed


def _ai_error_message(error: Exception) -> str:
    try:
        from openai import (
            APIConnectionError,
            APIStatusError,
            AuthenticationError,
            RateLimitError,
        )

        if isinstance(error, AuthenticationError):
            return (
                "The AI API key is invalid or was rejected. "
                "Check DEEPSEEK_API_KEY / OPENAI_API_KEY in the backend .env."
            )
        if isinstance(error, RateLimitError):
            return (
                "The AI provider rate-limited the request or the account has "
                "no balance left. Please try again later."
            )
        if isinstance(error, APIConnectionError):
            return (
                "Could not reach the AI provider. Check the internet "
                "connection and the configured API base URL."
            )
        if isinstance(error, APIStatusError):
            return (
                f"The AI provider returned an error "
                f"(HTTP {error.status_code}): {error.message}"
            )
    except ImportError:
        pass
    return f"AI service error: {error}"
import json
import re
from datetime import date, datetime
from typing import Any, Dict, List, Literal, Optional

from fastapi import APIRouter, Body, HTTPException
from openai import OpenAI
from pydantic import BaseModel, field_validator

from app.core.config import settings

router = APIRouter(
    prefix='/ai',
    tags=['ai'],
)

_selected_model = None
_client = None


def _get_client() -> Optional[OpenAI]:
    '''Return a cached OpenAI-compatible client for the configured provider.'''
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
            base_url=settings.openai_base_url or 'https://api.openai.com/v1',
        )
    return _client


class ParseRequest(BaseModel):
    text: str


def _number(value: Any, default: Optional[float] = 0.0) -> Optional[float]:
    '''Coerce values such as KES 10,000, 10k or 1.5m to a number.'''
    if value is None:
        return default
    if isinstance(value, bool):
        return default
    if isinstance(value, (int, float)):
        return float(value)

    text = str(value).strip().lower().replace(',', '')
    if not text:
        return default

    match = re.search(r'-?\d+(?:\.\d+)?', text)
    if match is None:
        return default

    amount = float(match.group(0))
    if 'million' in text or re.search(r'\d\s*m\b', text):
        amount *= 1_000_000
    elif 'thousand' in text or re.search(r'\d\s*k\b', text):
        amount *= 1_000
    return amount


def _normalise_currency(value: Optional[str]) -> Optional[str]:
    if value is None:
        return None
    raw = str(value).strip().upper()
    if not raw:
        return None

    aliases = {
        'KSH': 'KES',
        'KSHS': 'KES',
        'SHILLING': 'KES',
        'SHILLINGS': 'KES',
        'BOB': 'KES',
        '$': 'USD',
        'DOLLAR': 'USD',
        'DOLLARS': 'USD',
        'POUND': 'GBP',
        'POUNDS': 'GBP',
        'EURO': 'EUR',
        'EUROS': 'EUR',
        'NAIRA': 'NGN',
    }
    for alias, code in aliases.items():
        if alias in raw:
            return code
    match = re.search(r'\b[A-Z]{3}\b', raw)
    return match.group(0) if match else raw


def _normalise_due_date(value: Optional[str]) -> Optional[str]:
    if value is None:
        return None
    text = str(value).strip()
    if not text:
        return None

    iso = re.search(r'\b(\d{4}-\d{2}-\d{2})\b', text)
    if iso:
        return iso.group(1)

    for pattern in ('%d/%m/%Y', '%d-%m-%Y', '%Y/%m/%d', '%d %B %Y', '%d %b %Y'):
        try:
            return datetime.strptime(text, pattern).date().isoformat()
        except ValueError:
            continue
    return text


class ParsedItem(BaseModel):
    description: str = 'Service/Goods'
    quantity: float = 1
    price: float = 0

    @field_validator('quantity', 'price', mode='before')
    @classmethod
    def _coerce_number(cls, value: Any) -> float:
        return _number(value, 0.0) or 0.0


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
    currency: Optional[str] = 'KES'
    due_date: Optional[str] = None
    notes: Optional[str] = None
    items: List[ParsedItem] = []

    @field_validator('total_amount', mode='before')
    @classmethod
    def _coerce_total(cls, value: Any) -> Optional[float]:
        if value is None or str(value).strip() == '':
            return None
        return _number(value, None)


class InvoiceDraft(ParsedInvoice):
    currency: Optional[str] = None


class ChatTurn(BaseModel):
    role: Literal['user', 'assistant']
    content: str


class InvoiceChatRequest(BaseModel):
    message: str
    draft: InvoiceDraft = InvoiceDraft()
    history: List[ChatTurn] = []


class InvoiceUpdates(BaseModel):
    client_name: Optional[str] = None
    client_email: Optional[str] = None
    client_phone: Optional[str] = None
    client_address: Optional[str] = None
    business_name: Optional[str] = None
    business_email: Optional[str] = None
    business_phone: Optional[str] = None
    business_address: Optional[str] = None
    total_amount: Optional[float] = None
    currency: Optional[str] = None
    due_date: Optional[str] = None
    notes: Optional[str] = None
    items: Optional[List[ParsedItem]] = None

    @field_validator('total_amount', mode='before')
    @classmethod
    def _coerce_total(cls, value: Any) -> Optional[float]:
        if value is None or str(value).strip() == '':
            return None
        return _number(value, None)


class InvoiceChatResponse(BaseModel):
    updates: Dict[str, Any] = {}
    assistant_reply: str
    missing_fields: List[str] = []


def _normalise_updates(updates: InvoiceUpdates) -> Dict[str, Any]:
    result = updates.model_dump(exclude_unset=True)
    text_fields = (
        'client_name',
        'client_email',
        'client_phone',
        'client_address',
        'business_name',
        'business_email',
        'business_phone',
        'business_address',
        'notes',
    )
    for key in text_fields:
        if key in result and result[key] is not None:
            value = str(result[key]).strip()
            result[key] = value or None

    if 'currency' in result:
        currency = _normalise_currency(result.get('currency'))
        if currency:
            result['currency'] = currency
        else:
            result.pop('currency', None)

    if 'due_date' in result:
        result['due_date'] = _normalise_due_date(result.get('due_date'))
    return result


def _missing_labels(draft: Dict[str, Any]) -> List[str]:
    labels: List[str] = []
    if not draft.get('client_name'):
        labels.append('Client name')
    if not draft.get('client_email'):
        labels.append('Client email')
    if not draft.get('client_phone'):
        labels.append('Client phone')
    if not draft.get('client_address'):
        labels.append('Client address')
    if not draft.get('due_date'):
        labels.append('Due date')

    items = draft.get('items') or []
    has_priced_item = any(
        isinstance(item, dict)
        and str(item.get('description') or '').strip()
        and (_number(item.get('price'), 0.0) or 0.0) > 0
        for item in items
    )
    if not has_priced_item:
        labels.append('Invoice items')
    return labels


def _extract_json_object(raw: str) -> dict:
    '''Pull a JSON object out of a model reply.'''
    if not raw or not raw.strip():
        raise ValueError('The AI returned an empty response.')

    cleaned = raw.strip()
    fenced = re.search(
        r'```(?:json)?\s*(.*?)```', cleaned, re.DOTALL | re.IGNORECASE
    )
    if fenced:
        cleaned = fenced.group(1).strip()

    start = cleaned.find('{')
    end = cleaned.rfind('}')
    if start == -1 or end <= start:
        raise ValueError('The AI response did not contain a JSON object.')
    cleaned = cleaned[start:end + 1]

    return json.loads(cleaned)


_EXTRACTION_RULES = '''
- To [Name] / Kwa [Name] / Bill to [Name] indicates the client_name.
- From [Name] / Kutoka [Name] / By [Name] indicates the business_name.
- Associate an email, phone number or address with the nearest person/company.
- Understand English, Swahili, Sheng and mixed language, common typos, and
  voice-note style text. For example: kwa John, design elfu nane, kesho means
  client_name John, an item priced KES 8000, due tomorrow.
- Amount shorthand: 10k = 10,000; 1.5m = 1,500,000; elfu kumi = 10,000;
  mia moja = 100. Ksh, KES, bob and shillings mean KES. Dollar means USD;
  pound means GBP; euro means EUR.
- 3 hours at 2000 means quantity 3 and price 2000 (not total 6000).
  3 items for 6000 total means quantity 3 and price 2000.
- If only a total is given, use one item: description Service/Goods,
  quantity 1, price equal to the total.
- Convert relative due dates (tomorrow, kesho, in 7 days, baada ya siku 7,
  net 30, next Friday) to an ISO date using today's date.
- Normalise currency to its 3-letter code (Ksh -> KES).
- Do not invent names, emails, phones, addresses, dates or prices.
'''


def _chat_prompt(request: InvoiceChatRequest) -> str:
    draft = request.draft.model_dump()
    history = '\n'.join(
        f'{turn.role.upper()}: {turn.content}' for turn in request.history[-12:]
    ) or '(no previous conversation)'

    return f'''
You are the InvoiceSnap intelligent invoice assistant. You help a business owner
complete an invoice through natural conversation.

CURRENT INVOICE (the values already in the form):
{json.dumps(draft, ensure_ascii=False)}

CONVERSATION SO FAR:
{history}

NEW USER MESSAGE:
{request.message}

Today's date is {date.today().isoformat()}. Use this exact date for relative
dates.

Your job:
1. Treat CURRENT INVOICE as the source of truth.
2. Apply only what the new message asks for. Follow-ups may correct earlier
   values, add/remove/update line items, change quantities or prices, change
   the client, set due dates, add notes, or ask what is still missing.
3. Preserve every field the user did not mention by OMITTING it from updates.
4. To clear a field, include it in updates with null.
5. When line items change, return the COMPLETE new items list, not just one row.
6. If the user changes the total, update the affected item price or items too.
7. If the user says that one, the second item, the same client, etc., resolve
   it from CURRENT INVOICE and the conversation.
8. Do not invent missing details. Ask for them in assistant_reply.

Extraction rules:
{_EXTRACTION_RULES}

Return ONLY raw JSON. The top-level keys must be:
- updates: an object containing ONLY the fields that changed. It may contain
  client_name, client_email, client_phone, client_address, business_name,
  business_email, business_phone, business_address, total_amount, currency,
  due_date, notes and items. Each item has description, quantity and price.
- assistant_reply: one to three short, friendly sentences saying what changed
  and asking for the most important missing detail.
- missing_fields: a list of short human labels for details still missing.

The updates object may be empty if the user only asked a question. Never include
markdown or text outside the JSON object.
'''


@router.post('/chat-invoice', response_model=InvoiceChatResponse)
async def chat_invoice(request: InvoiceChatRequest = Body(...)):
    '''Conversational invoice autofill with the current form as context.'''
    client = _get_client()
    if client is None:
        raise HTTPException(
            status_code=500,
            detail=(
                'AI is not configured. Set DEEPSEEK_API_KEY (or OPENAI_API_KEY) '
                'in the backend .env file and restart the server.'
            ),
        )

    try:
        completion = client.chat.completions.create(
            model=_selected_model or settings.deepseek_model,
            messages=[
                {
                    'role': 'system',
                    'content': (
                        'You are a precise invoice data assistant. '
                        'Follow the requested JSON schema exactly.'
                    ),
                },
                {'role': 'user', 'content': _chat_prompt(request)},
            ],
            response_format={'type': 'json_object'},
            temperature=0,
            max_tokens=2000,
        )
    except Exception as e:
        raise HTTPException(status_code=502, detail=_ai_error_message(e)) from e

    raw_text = completion.choices[0].message.content or ''
    print(f'AI Chat Raw Response: {raw_text}')

    try:
        data = _extract_json_object(raw_text)
        raw_updates = data.get('updates')
        if not isinstance(raw_updates, dict):
            raw_updates = {
                key: value
                for key, value in data.items()
                if key not in ('assistant_reply', 'missing_fields')
            }
        updates = _normalise_updates(InvoiceUpdates.model_validate(raw_updates))

        merged = request.draft.model_dump()
        merged.update(updates)

        reply = str(data.get('assistant_reply') or '').strip()
        if not reply:
            changed = ', '.join(updates.keys()).replace('_', ' ')
            reply = (
                f'Updated {changed}. What should I fill in next?'
                if changed
                else 'Got it. What would you like to change or add?'
            )
        missing = _missing_labels(merged)
        return InvoiceChatResponse(
            updates=updates,
            assistant_reply=reply,
            missing_fields=missing,
        )
    except Exception as e:
        print(f'AI Chat Parsing Error: {e}')
        raise HTTPException(
            status_code=502,
            detail=(
                'The AI returned a response that could not be read. '
                f'Please try again. ({e})'
            ),
        ) from e


@router.post('/parse-invoice', response_model=ParsedInvoice)
async def parse_invoice(request: ParseRequest = Body(...)):
    '''One-shot extraction kept for older app versions and integrations.'''
    client = _get_client()
    if client is None:
        raise HTTPException(
            status_code=500,
            detail=(
                'AI is not configured. Set DEEPSEEK_API_KEY (or OPENAI_API_KEY) '
                'in the backend .env file and restart the server.'
            ),
        )

    prompt = f'''
You are an intelligent data extraction assistant for an invoice app.
Extract structured invoice information from informal text that may contain
typos or a Swahili/English mix.

Text:
{request.text}

Today's date is {date.today().isoformat()} - use this as the reference for
relative dates.

Extraction rules:
{_EXTRACTION_RULES}

Return ONLY raw JSON with exactly these keys:
client_name, client_email, client_phone, client_address, business_name,
business_email, business_phone, business_address, total_amount, currency,
due_date, notes, items.
items is a list of objects with keys: description, quantity, price.
Use null for any field that is not mentioned - do not invent values.
'''

    try:
        completion = client.chat.completions.create(
            model=_selected_model or settings.deepseek_model,
            messages=[
                {
                    'role': 'system',
                    'content': (
                        'You are a helpful assistant that extracts JSON data '
                        'from text.'
                    ),
                },
                {'role': 'user', 'content': prompt},
            ],
            response_format={'type': 'json_object'},
            temperature=0,
            max_tokens=1500,
        )
    except Exception as e:
        raise HTTPException(status_code=502, detail=_ai_error_message(e)) from e

    raw_text = completion.choices[0].message.content or ''
    print(f'AI Raw Response: {raw_text}')

    try:
        data = _extract_json_object(raw_text)
        parsed = ParsedInvoice.model_validate(data)
    except Exception as e:
        print(f'AI Parsing Error: {e}')
        raise HTTPException(
            status_code=502,
            detail=(
                'The AI returned a response that could not be read. '
                f'Please try again. ({e})'
            ),
        ) from e

    parsed.currency = _normalise_currency(parsed.currency)
    parsed.due_date = _normalise_due_date(parsed.due_date)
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
                'The AI API key is invalid or was rejected. '
                'Check DEEPSEEK_API_KEY / OPENAI_API_KEY in the backend .env.'
            )
        if isinstance(error, RateLimitError):
            return (
                'The AI provider rate-limited the request or the account has '
                'no balance left. Please try again later.'
            )
        if isinstance(error, APIConnectionError):
            return (
                'Could not reach the AI provider. Check the internet '
                'connection and the configured API base URL.'
            )
        if isinstance(error, APIStatusError):
            return (
                f'The AI provider returned an error '
                f'(HTTP {error.status_code}): {error.message}'
            )
    except ImportError:
        pass
    return f'AI service error: {error}'

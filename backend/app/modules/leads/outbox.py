"""Transactional outbox for mobile leads -> employee CRM.

FastAPI never writes into the CRM database and never creates a booking. It only
stores the lead, records an outbox row in the same transaction, and a separate
dispatcher POSTs a signed event to the CRM's inbound endpoint. The CRM owns the
manager notification and deduplicates on `Idempotency-Key`.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
import hashlib
import hmac
import json
import logging
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

from sqlalchemy import select
from sqlalchemy.orm import Session

from ...core.config.settings import Settings, get_settings
from ...db.models.lead_delivery_outbox import LeadDeliveryOutbox

logger = logging.getLogger(__name__)

MOBILE_SOURCE = 'mobile_app'
SECRET_MIN_LENGTH = 32
_BACKOFF_SECONDS = (30, 120, 600, 1800, 3600, 7200)


def enqueue_event(
    db: Session,
    *,
    lead_type: str,
    lead_id: str,
    event: str,
    payload: dict[str, object],
) -> None:
    """Add an outbox row to the caller's transaction (no commit here).

    A second enqueue of the same (event, lead) is a no-op, so retries and
    double calls never produce a second delivery.
    """
    dedup_key = f'{event}:{lead_type}:{lead_id}'
    exists = db.scalar(
        select(LeadDeliveryOutbox.id).where(LeadDeliveryOutbox.dedup_key == dedup_key)
    )
    if exists is not None:
        return
    db.add(
        LeadDeliveryOutbox(
            lead_type=lead_type,
            lead_id=lead_id,
            event=event,
            dedup_key=dedup_key,
            payload={'event': event, 'leadType': lead_type, 'leadId': lead_id, **payload},
        )
    )


def enqueue_redaction(db: Session, *, lead_type: str, lead_id: str) -> None:
    """Tell the CRM to erase the personal data it copied for this lead.

    Call from the account-deletion flow in the same transaction that redacts
    the FastAPI row. The CRM must replace name, phone, comment and child data.
    """
    enqueue_event(db, lead_type=lead_type, lead_id=lead_id, event='redacted', payload={})


def sign(secret: str, timestamp: str, body: bytes) -> str:
    mac = hmac.new(secret.encode(), timestamp.encode() + b'.' + body, hashlib.sha256)
    return mac.hexdigest()


@dataclass(frozen=True)
class SendResult:
    status_code: int | None
    error: str | None = None


Sender = Callable[[str, dict[str, str], bytes, int], SendResult]


def _http_sender(url: str, headers: dict[str, str], body: bytes, timeout: int) -> SendResult:
    request = Request(url, data=body, headers=headers, method='POST')
    try:
        with urlopen(request, timeout=timeout) as response:  # noqa: S310 - operator-configured URL
            return SendResult(status_code=response.status)
    except HTTPError as exc:
        return SendResult(status_code=exc.code)
    except (URLError, TimeoutError, OSError) as exc:
        return SendResult(status_code=None, error=type(exc).__name__)


def delivery_enabled(settings: Settings) -> bool:
    secret = settings.crm_lead_webhook_secret or ''
    return bool(settings.crm_lead_webhook_url) and len(secret) >= SECRET_MIN_LENGTH


def _next_delay(attempts: int) -> timedelta:
    return timedelta(seconds=_BACKOFF_SECONDS[min(attempts, len(_BACKOFF_SECONDS)) - 1])


def dispatch_pending(
    db: Session,
    *,
    settings: Settings | None = None,
    sender: Sender | None = None,
    now: datetime | None = None,
    batch_size: int = 50,
) -> dict[str, int]:
    """Deliver due outbox rows. Safe to run repeatedly and from one process."""
    settings = settings or get_settings()
    counts = {'delivered': 0, 'retry': 0, 'dead': 0, 'skipped': 0}
    if not delivery_enabled(settings):
        counts['skipped'] = 1
        return counts
    send = sender or _http_sender
    now = now or datetime.now(UTC)
    rows = db.scalars(
        select(LeadDeliveryOutbox)
        .where(LeadDeliveryOutbox.status == 'pending', LeadDeliveryOutbox.next_attempt_at <= now)
        .order_by(LeadDeliveryOutbox.created_at)
        .limit(batch_size)
    ).all()
    for row in rows:
        body = json.dumps(row.payload, ensure_ascii=False, separators=(',', ':')).encode()
        timestamp = str(int(now.timestamp()))
        headers = {
            'Content-Type': 'application/json',
            'Idempotency-Key': row.dedup_key,
            'X-BoomBala-Timestamp': timestamp,
            'X-BoomBala-Signature': 'v1=' + sign(settings.crm_lead_webhook_secret, timestamp, body),
        }
        result = send(
            settings.crm_lead_webhook_url,
            headers,
            body,
            settings.crm_lead_webhook_timeout_seconds,
        )
        row.attempts += 1
        code = result.status_code
        if code is not None and 200 <= code < 300 or code == 409:
            # 409 = the CRM already holds this idempotency key: delivered.
            row.status = 'delivered'
            row.delivered_at = now
            row.last_error = None
            counts['delivered'] += 1
        elif (
            code is not None and 400 <= code < 500 and code not in (408, 429)
        ) or row.attempts >= settings.crm_lead_delivery_max_attempts:
            row.status = 'dead'
            row.last_error = f'http_{code}' if code else (result.error or 'error')
            counts['dead'] += 1
            logger.error('Lead outbox %s is dead after %s attempts: %s', row.id, row.attempts, row.last_error)
        else:
            row.last_error = f'http_{code}' if code else (result.error or 'error')
            row.next_attempt_at = now + _next_delay(row.attempts)
            counts['retry'] += 1
    db.commit()
    return counts

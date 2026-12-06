"""Transactional outbox for mobile leads -> employee CRM.

FastAPI never writes into the CRM database and never creates a booking. It only
stores the lead, records an outbox row in the same transaction, and a separate
dispatcher POSTs a signed event to the CRM's inbound endpoint. The CRM owns the
manager notification and deduplicates on `Idempotency-Key`.

Delivery safety properties (see docs/release/BIRTHDAY_REQUEST_TO_CRM.md):
- One row is claimed with an atomic compare-and-set lease before it is sent, so
  concurrent dispatchers never send the same row at once. A crash after the CRM
  accepted but before the local commit leaves the lease to expire; the row is
  then re-sent with the same Idempotency-Key and the CRM answers "duplicate".
- `redacted` is a terminal tombstone: queued `created` copies are suppressed,
  and `redacted` waits while a `created` for the same lead is in flight.
- The timestamp is generated immediately before each send; redirects are never
  followed; staging/production require HTTPS.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
import hashlib
import hmac
import json
import logging
from time import monotonic
from urllib.error import HTTPError, URLError
from urllib.parse import urlparse
from urllib.request import HTTPRedirectHandler, Request, build_opener

from sqlalchemy import func, or_, select, update as _update


def update(*args, **kwargs):  # noqa: ANN002, ANN003, ANN201
    """Bulk UPDATE that never evaluates criteria against in-session objects."""
    return _update(*args, **kwargs).execution_options(synchronize_session=False)

from sqlalchemy.orm import Session

from ...core.config.settings import Settings, get_settings
from ...db.models.lead_delivery_outbox import LeadDeliveryOutbox as Outbox

logger = logging.getLogger(__name__)

SECRET_MIN_LENGTH = 32
LEASE_SLACK_SECONDS = 60
_BACKOFF_SECONDS = (30, 120, 600, 1800, 3600, 7200)
MAX_RETRY_AFTER_SECONDS = 6 * 3600
# Only an explicit, permanent rejection of this very request kills a lead.
# 401/403 (secret rotation, clock skew), 408, 409 without confirmation, 425, 429,
# 5xx and network errors are transient: the row keeps retrying and the health
# check alerts when it is stuck. Nothing is dropped because the CRM was down.
_PERMANENT_REJECTIONS = frozenset({400, 404, 405, 410, 413, 414, 415, 422})


def enqueue_event(
    db: Session,
    *,
    lead_type: str,
    lead_id: str,
    event: str,
    payload: dict[str, object],
) -> None:
    """Add an outbox row to the caller's transaction (no commit here).

    A second enqueue of the same (event, lead) is a no-op.
    """
    dedup_key = f'{event}:{lead_type}:{lead_id}'
    if db.scalar(select(Outbox.id).where(Outbox.dedup_key == dedup_key)) is not None:
        return
    db.add(
        Outbox(
            lead_type=lead_type,
            lead_id=lead_id,
            event=event,
            dedup_key=dedup_key,
            payload={'event': event, 'leadType': lead_type, 'leadId': lead_id, **payload},
        )
    )


def enqueue_redaction(db: Session, *, lead_type: str, lead_id: str) -> None:
    """Terminal tombstone: the CRM must erase its copy and ignore later `created`.

    Call inside the account-deletion transaction, after `suppress_unsent_created`.
    """
    enqueue_event(db, lead_type=lead_type, lead_id=lead_id, event='redacted', payload={})


def suppress_unsent_created(db: Session, *, lead_type: str, lead_id: str) -> None:
    """Scrub and cancel every not-yet-delivered `created` row for this lead.

    A dispatcher that already claimed the row may still send it; `redacted`
    waits for that attempt to finish (see `_redaction_blocked`).
    """
    for row in db.scalars(
        select(Outbox).where(
            Outbox.lead_type == lead_type, Outbox.lead_id == lead_id, Outbox.event == 'created'
        )
    ).all():
        row.payload = {
            k: (None if k in _PII_KEYS and v is not None else v) for k, v in row.payload.items()
        }
        if row.status == 'pending':
            row.status = 'suppressed'
        db.add(row)


_PII_KEYS = frozenset(
    {'customerName', 'phone', 'email', 'message', 'comment', 'childName', 'childBirthDate'}
)


def sign(secret: str, timestamp: str, body: bytes) -> str:
    mac = hmac.new(secret.encode(), timestamp.encode() + b'.' + body, hashlib.sha256)
    return mac.hexdigest()


@dataclass(frozen=True)
class SendResult:
    status_code: int | None
    error: str | None = None
    body: bytes | None = None
    retry_after: int | None = None


Sender = Callable[[str, dict[str, str], bytes, int], SendResult]


class _NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):  # noqa: ANN002, ANN003, ANN201
        return None


def _http_sender(url: str, headers: dict[str, str], body: bytes, timeout: int) -> SendResult:
    request = Request(url, data=body, headers=headers, method='POST')
    opener = build_opener(_NoRedirect)
    try:
        with opener.open(request, timeout=timeout) as response:  # noqa: S310 - operator URL, https enforced
            return SendResult(status_code=response.status)
    except HTTPError as exc:
        try:
            raw = exc.read(4096)
        except Exception:  # noqa: BLE001
            raw = None
        retry_after = None
        try:
            retry_after = int(exc.headers.get('Retry-After', ''))
        except (TypeError, ValueError, AttributeError):
            pass
        return SendResult(status_code=exc.code, body=raw, retry_after=retry_after)
    except (URLError, TimeoutError, OSError) as exc:
        return SendResult(status_code=None, error=type(exc).__name__)


def config_problem(settings: Settings) -> str | None:
    """None when delivery is fully configured; else a short reason (no secrets)."""
    if not settings.crm_lead_webhook_url:
        return 'url_not_set'
    if len(settings.crm_lead_webhook_secret or '') < SECRET_MIN_LENGTH:
        return 'secret_missing_or_short'
    parsed = urlparse(settings.crm_lead_webhook_url)
    if not parsed.hostname:
        return 'url_invalid'
    if parsed.scheme != 'https' and (settings.is_staging or settings.is_production):
        return 'https_required'
    if parsed.scheme not in ('http', 'https'):
        return 'url_invalid'
    return None


def delivery_enabled(settings: Settings) -> bool:
    return config_problem(settings) is None


def _next_delay(attempts: int) -> timedelta:
    return timedelta(seconds=_BACKOFF_SECONDS[min(max(attempts, 1), len(_BACKOFF_SECONDS)) - 1])


def _is_confirmed_duplicate(result: SendResult, idempotency_key: str) -> bool:
    """Only a 409 that explicitly names this event as already stored counts."""
    if result.status_code != 409 or not result.body:
        return False
    try:
        data = json.loads(result.body)
    except ValueError:
        return False
    return (
        isinstance(data, dict)
        and data.get('status') == 'duplicate'
        and data.get('idempotencyKey') == idempotency_key
    )


def _unlocked(now: datetime):  # noqa: ANN202
    return or_(Outbox.locked_until.is_(None), Outbox.locked_until <= now)


def _redaction_blocked(db: Session, row: Outbox, now: datetime) -> bool:
    """`redacted` must follow, never precede, any in-flight `created` send."""
    db.execute(
        update(Outbox)
        .where(
            Outbox.lead_type == row.lead_type,
            Outbox.lead_id == row.lead_id,
            Outbox.event == 'created',
            Outbox.status == 'pending',
            _unlocked(now),
        )
        .values(status='suppressed')
    )
    db.commit()
    in_flight = db.scalar(
        select(func.count())
        .select_from(Outbox)
        .where(
            Outbox.lead_type == row.lead_type,
            Outbox.lead_id == row.lead_id,
            Outbox.event == 'created',
            Outbox.locked_until > now,
        )
    )
    return bool(in_flight)


def _has_tombstone(db: Session, row: Outbox) -> bool:
    return db.scalar(
        select(func.count())
        .select_from(Outbox)
        .where(Outbox.lead_type == row.lead_type, Outbox.lead_id == row.lead_id, Outbox.event == 'redacted')
    ) > 0


def _claim(db: Session, row: Outbox, now: datetime, lease: timedelta) -> datetime | None:
    lease_until = now + lease
    result = db.execute(
        update(Outbox)
        .where(Outbox.id == row.id, Outbox.status == 'pending', Outbox.next_attempt_at <= now, _unlocked(now))
        .values(locked_until=lease_until, attempts=Outbox.attempts + 1)
    )
    db.commit()
    return lease_until if result.rowcount == 1 else None


def _finalize(
    db: Session,
    row_id: str,
    *,
    status: str,
    now: datetime,
    error: str | None,
    next_attempt_at: datetime | None = None,
    lease_until: datetime | None = None,
) -> None:
    """Record an outcome. Delivery is a fact and is always recorded; any other
    outcome is ignored by a worker whose lease already expired (another worker
    owns the row and may have delivered it)."""
    values: dict[str, object] = {'locked_until': None, 'last_error': error}
    if status == 'delivered':
        values['delivered_at'] = now
    if next_attempt_at is not None:
        values['next_attempt_at'] = next_attempt_at
    conditions = [Outbox.id == row_id, Outbox.status == 'pending']
    if status != 'delivered' and lease_until is not None:
        conditions.append(Outbox.locked_until == lease_until)
    db.execute(update(Outbox).where(*conditions).values(status=status, **values))
    # Release our own lease even when the row was suppressed mid-flight (redacted waits on it).
    release = [Outbox.id == row_id]
    if lease_until is not None:
        release.append(Outbox.locked_until == lease_until)
    db.execute(update(Outbox).where(*release).values(locked_until=None))
    db.commit()


def dispatch_pending(
    db: Session,
    *,
    settings: Settings | None = None,
    sender: Sender | None = None,
    now: datetime | None = None,
    clock: Callable[[], datetime] | None = None,
    batch_size: int = 20,
    max_batch_seconds: float = 45.0,
) -> dict[str, int]:
    """Deliver due outbox rows. Safe to run concurrently and repeatedly."""
    settings = settings or get_settings()
    counts = {'delivered': 0, 'retry': 0, 'dead': 0, 'suppressed': 0, 'skipped': 0}
    if not delivery_enabled(settings):
        counts['skipped'] = 1
        return counts
    send = sender or _http_sender
    clock = clock or ((lambda: now) if now is not None else (lambda: datetime.now(UTC)))
    lease = timedelta(seconds=settings.crm_lead_webhook_timeout_seconds + LEASE_SLACK_SECONDS)
    deadline = monotonic() + max_batch_seconds
    due = clock()
    candidates = db.scalars(
        select(Outbox)
        .where(Outbox.status == 'pending', Outbox.next_attempt_at <= due, _unlocked(due))
        .order_by(Outbox.created_at, Outbox.event.desc())  # 'created' before 'redacted'
        .limit(batch_size)
    ).all()
    for candidate in candidates:
        if monotonic() >= deadline:
            break
        now_ = clock()
        if candidate.event == 'redacted' and _redaction_blocked(db, candidate, now_):
            continue
        if candidate.event == 'created' and _has_tombstone(db, candidate):
            db.execute(update(Outbox).where(Outbox.id == candidate.id, Outbox.status == 'pending').values(status='suppressed'))
            db.commit()
            counts['suppressed'] += 1
            continue
        lease_until = _claim(db, candidate, now_, lease)
        if lease_until is None:
            continue
        # Re-read after the claim: a deletion may have scrubbed or suppressed it.
        row = db.scalars(select(Outbox).where(Outbox.id == candidate.id).execution_options(populate_existing=True)).one()
        if row.status != 'pending':
            _finalize(db, row.id, status=row.status, now=now_, error=None, lease_until=lease_until)
            counts['suppressed'] += 1
            continue
        body = json.dumps(row.payload, ensure_ascii=False, separators=(',', ':')).encode()
        timestamp = str(int(clock().timestamp()))  # generated right before the send
        headers = {
            'Content-Type': 'application/json',
            'Idempotency-Key': row.dedup_key,
            'X-BoomBala-Timestamp': timestamp,
            'X-BoomBala-Signature': 'v1=' + sign(settings.crm_lead_webhook_secret, timestamp, body),
        }
        try:
            result = send(settings.crm_lead_webhook_url, headers, body, settings.crm_lead_webhook_timeout_seconds)
        except Exception as exc:  # noqa: BLE001 - a broken sender must not stall the batch
            result = SendResult(status_code=None, error=type(exc).__name__)
        code = result.status_code
        finished = clock()
        error = f'http_{code}' if code else (result.error or 'error')
        if (code is not None and 200 <= code < 300) or _is_confirmed_duplicate(result, row.dedup_key):
            _finalize(db, row.id, status='delivered', now=finished, error=None, lease_until=lease_until)
            counts['delivered'] += 1
        elif code is not None and (300 <= code < 400 or code in _PERMANENT_REJECTIONS):
            _finalize(
                db, row.id, status='dead', now=finished, lease_until=lease_until,
                error='redirect_refused' if code >= 300 and code < 400 else error,
            )
            counts['dead'] += 1
            logger.error('Lead outbox %s rejected permanently: %s', row.id, error)
        else:
            delay = _next_delay(row.attempts)
            if result.retry_after:
                delay = max(delay, timedelta(seconds=min(result.retry_after, MAX_RETRY_AFTER_SECONDS)))
            _finalize(
                db, row.id, status='pending', now=finished, error=error,
                next_attempt_at=finished + delay, lease_until=lease_until,
            )
            counts['retry'] += 1
    return counts


def metrics(
    db: Session, *, now: datetime | None = None, stuck_attempts: int = 12
) -> dict[str, object]:
    now = now or datetime.now(UTC)
    by_status = dict(db.execute(select(Outbox.status, func.count()).group_by(Outbox.status)).all())
    oldest = db.scalar(select(func.min(Outbox.created_at)).where(Outbox.status == 'pending'))
    if oldest is not None and oldest.tzinfo is None:
        oldest = oldest.replace(tzinfo=UTC)
    return {
        'pending': by_status.get('pending', 0),
        'dead': by_status.get('dead', 0),
        'suppressed': by_status.get('suppressed', 0),
        'delivered': by_status.get('delivered', 0),
        'stuck': db.scalar(select(func.count()).select_from(Outbox).where(Outbox.status == 'pending', Outbox.attempts >= stuck_attempts)) or 0,
        'retrying': db.scalar(select(func.count()).select_from(Outbox).where(Outbox.status == 'pending', Outbox.attempts > 0)) or 0,
        'max_attempts_pending': db.scalar(select(func.max(Outbox.attempts)).where(Outbox.status == 'pending')) or 0,
        'oldest_pending_age_seconds': int((now - oldest).total_seconds()) if oldest else 0,
    }


def requeue_dead(db: Session, *, lead_id: str | None = None, now: datetime | None = None) -> int:
    """Operator retry. Safe to repeat: the CRM dedups on Idempotency-Key and a
    `created` row for an already-redacted lead is suppressed at dispatch."""
    now = now or datetime.now(UTC)
    stmt = (
        update(Outbox)
        .where(Outbox.status == 'dead')
        .values(status='pending', attempts=0, next_attempt_at=now, locked_until=None, last_error=None)
    )
    if lead_id:
        stmt = stmt.where(Outbox.lead_id == lead_id)
    result = db.execute(stmt)
    db.commit()
    return result.rowcount or 0

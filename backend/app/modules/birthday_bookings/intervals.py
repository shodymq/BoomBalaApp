"""Birthday booking windows in business time.

A birthday booking lasts exactly four hours and starts on a whole-hour grid.
Working hours come from the branch's text field ("10:00-22:00"). When they
cannot be parsed the window is refused: nothing is guessed. Preparation
buffer is a separate occupancy concern and is not applied to this interval.
"""

from __future__ import annotations

from datetime import UTC, date, datetime, time, timedelta
import re
from zoneinfo import ZoneInfo

from ...core.exceptions.http import DomainHTTPException


BUSINESS_TZ = ZoneInfo('Asia/Almaty')
BOOKING_DURATION = timedelta(hours=4)
START_STEP_MINUTES = 60
RELEASE_BUFFER_MINUTES = 0
_HOURS_PATTERN = re.compile(r'^\s*(\d{1,2}):(\d{2})\s*[-–—]\s*(\d{1,2}):(\d{2})\s*$')
_MINUTES_PER_DAY = 24 * 60


def parse_start_time(value: str) -> time:
    try:
        hours, minutes = (int(part) for part in value.split(':'))
        parsed = time(hours, minutes)
    except (TypeError, ValueError):
        raise DomainHTTPException(
            code='invalid_start_time',
            message='Start time must be HH:MM.',
            status_code=422,
        ) from None
    if parsed.minute != 0:
        raise DomainHTTPException(
            code='invalid_start_time',
            message='Start time must be on a whole-hour step.',
            status_code=422,
        )
    return parsed


def window_from_start(booking_date: date, start: time) -> tuple[datetime, datetime]:
    starts_at = datetime.combine(booking_date, start, tzinfo=BUSINESS_TZ)
    return starts_at, starts_at + BOOKING_DURATION


def window_from_slot(booking_date: date, slot_start: time, slot_end: time) -> tuple[datetime, datetime]:
    if slot_start.minute != 0 or slot_start.second != 0 or slot_start.microsecond != 0:
        raise DomainHTTPException(
            code='invalid_start_time',
            message='Start time must be on a whole hour.',
            status_code=422,
        )
    starts_at = datetime.combine(booking_date, slot_start, tzinfo=BUSINESS_TZ)
    end_date = booking_date if slot_end > slot_start else booking_date + timedelta(days=1)
    ends_at = datetime.combine(end_date, slot_end, tzinfo=BUSINESS_TZ)
    if ends_at - starts_at != BOOKING_DURATION:
        raise DomainHTTPException(
            code='invalid_slot_duration',
            message='A birthday booking slot must last exactly four hours.',
            status_code=409,
        )
    return starts_at, ends_at


def validate_booking_window(
    starts_at: datetime,
    ends_at: datetime,
    working_hours: str,
    *,
    now: datetime | None = None,
) -> None:
    """Apply every booking-window invariant at the shared service boundary.

    Both free-time starts and legacy catalog slots must pass this validator.
    Keeping the checks here prevents a slot-id path from silently accepting a
    non-hour start, a non-four-hour slot, an out-of-hours interval, or a past
    reservation.
    """
    local_start = starts_at.astimezone(BUSINESS_TZ)
    if local_start.minute % START_STEP_MINUTES != 0:
        raise DomainHTTPException(
            code='invalid_start_time',
            message='Start time must be on a whole-hour step.',
            status_code=422,
        )
    if ends_at - starts_at != BOOKING_DURATION:
        raise DomainHTTPException(
            code='invalid_booking_duration',
            message='Birthday bookings must last exactly four hours.',
            status_code=422,
        )
    ensure_within_working_hours(starts_at, ends_at, working_hours)
    ensure_not_in_past(starts_at, now=now)


def ensure_release_buffer(buffer_minutes: int) -> None:
    """Reject unapproved occupancy buffers for the current release contract."""
    if buffer_minutes != RELEASE_BUFFER_MINUTES:
        raise DomainHTTPException(
            code='booking_buffer_not_supported',
            message='The current booking release requires a zero-minute buffer.',
            status_code=409,
        )


def parse_working_hours(text: str) -> tuple[int, int] | None:
    """Opening and closing as minutes from local midnight; closing may be 1440 (24:00)."""
    match = _HOURS_PATTERN.match(text or '')
    if match is None:
        return None
    open_h, open_m, close_h, close_m = (int(group) for group in match.groups())
    if open_h > 23 or open_m > 59 or close_h > 24 or close_m > 59:
        return None
    opening = open_h * 60 + open_m
    closing = close_h * 60 + close_m
    if close_h == 24 and close_m != 0:
        return None
    if closing > _MINUTES_PER_DAY or closing <= opening:
        return None
    return opening, closing


def ensure_within_working_hours(starts_at: datetime, ends_at: datetime, working_hours: str) -> None:
    hours = parse_working_hours(working_hours)
    if hours is None:
        raise DomainHTTPException(
            code='branch_hours_unknown',
            message='The branch working hours are not configured; the booking cannot be checked.',
            status_code=409,
        )
    local_start = starts_at.astimezone(BUSINESS_TZ)
    local_end = ends_at.astimezone(BUSINESS_TZ)
    if local_start.date() != local_end.date():
        raise DomainHTTPException(
            code='outside_working_hours',
            message='The booking must finish within the branch working hours.',
            status_code=409,
        )
    start_minute = local_start.hour * 60 + local_start.minute
    end_minute = local_end.hour * 60 + local_end.minute
    opening, closing = hours
    if start_minute < opening or end_minute > closing:
        raise DomainHTTPException(
            code='outside_working_hours',
            message='The booking must fall within the branch working hours.',
            status_code=409,
        )


def ensure_not_in_past(starts_at: datetime, now: datetime | None = None) -> None:
    current = now or datetime.now(UTC)
    if starts_at <= current:
        raise DomainHTTPException(
            code='start_in_past',
            message='A booking cannot start in the past.',
            status_code=409,
        )

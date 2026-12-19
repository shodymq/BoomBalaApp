"""Validate a birthday XLSX export without writing business data.

The default and currently supported mode is a redacted dry-run. It produces a
reconciliation report containing row numbers, deterministic fingerprints and
reason codes, never customer names, phone numbers, notes, or payment amounts.
An eventual write mode must be implemented as a separate reviewed importer
with an explicit mapping confirmation and a database transaction.
"""

from __future__ import annotations

import argparse
from collections import defaultdict
from dataclasses import asdict, dataclass
from datetime import date, datetime, time, timedelta
import hashlib
import json
from pathlib import Path
import re
import sys
from typing import Any

from openpyxl import load_workbook


REQUIRED_COLUMNS = {
    'row_id', 'branch', 'room', 'date', 'start_time', 'end_time',
    'customer_name', 'phone', 'payment_amount', 'payment_method',
}
PAYMENT_METHODS = {'cash', 'card_terminal', 'bank_transfer', 'other_manual'}
HEADER_ALIASES = {
    'id': 'row_id',
    'import_row_id': 'row_id',
    'source_row_id': 'row_id',
    'branch_name': 'branch',
    'branch': 'branch',
    'room_name': 'room',
    'room': 'room',
    'booking_date': 'date',
    'date': 'date',
    'start': 'start_time',
    'start_time': 'start_time',
    'end': 'end_time',
    'end_time': 'end_time',
    'name': 'customer_name',
    'customer_name': 'customer_name',
    'phone': 'phone',
    'payment': 'payment_amount',
    'payment_amount': 'payment_amount',
    'payment_method': 'payment_method',
}


@dataclass(frozen=True)
class ImportRow:
    row_number: int
    row_id: str | None
    branch_name: str
    room_name: str
    booking_date: date | None
    starts_at: datetime | None
    ends_at: datetime | None
    payment_amount_present: bool
    payment_method: str
    fingerprint: str


@dataclass
class RowFinding:
    row_number: int
    fingerprint: str
    status: str
    reasons: list[str]
    branch_id: str | None = None
    room_id: str | None = None
    has_payment_amount: bool = False
    payment_method_known: bool = False


def normalize_header(value: Any) -> str:
    text = str(value or '').strip().casefold()
    text = re.sub(r'[^a-z0-9]+', '_', text).strip('_')
    return HEADER_ALIASES.get(text, text)


def normalize_name(value: Any) -> str:
    return ' '.join(str(value or '').split()).casefold()


def parse_date(value: Any) -> date | None:
    if isinstance(value, datetime):
        return value.date()
    if isinstance(value, date):
        return value
    text = str(value or '').strip()
    if not text:
        return None
    for pattern in ('%Y-%m-%d', '%d.%m.%Y', '%d/%m/%Y'):
        try:
            return datetime.strptime(text, pattern).date()
        except ValueError:
            continue
    return None


def parse_time(value: Any) -> time | None:
    if isinstance(value, datetime):
        return value.time().replace(second=0, microsecond=0)
    if isinstance(value, time):
        return value.replace(second=0, microsecond=0)
    text = str(value or '').strip()
    for pattern in ('%H:%M', '%H:%M:%S'):
        try:
            return datetime.strptime(text, pattern).time()
        except ValueError:
            continue
    return None


def parse_amount(value: Any) -> float | None:
    if value is None or value == '':
        return None
    if isinstance(value, (int, float)):
        return float(value)
    text = str(value).replace(' ', '').replace(',', '.').strip()
    try:
        return float(text)
    except ValueError:
        return None


def fingerprint(row: ImportRow) -> str:
    parts = [
        normalize_name(row.row_id or ''), normalize_name(row.branch_name),
        normalize_name(row.room_name), row.booking_date.isoformat() if row.booking_date else '',
        row.starts_at.isoformat() if row.starts_at else '', row.ends_at.isoformat() if row.ends_at else '',
    ]
    return hashlib.sha256('|'.join(parts).encode('utf-8')).hexdigest()[:24]


def load_rows(path: Path) -> list[ImportRow]:
    workbook = load_workbook(path, read_only=True, data_only=True)
    try:
        sheet = workbook.active
        values = sheet.iter_rows(values_only=True)
        header_values = next(values, None)
        if header_values is None:
            raise ValueError('worksheet_has_no_header')
        headers = [normalize_header(value) for value in header_values]
        missing = sorted(REQUIRED_COLUMNS - set(headers))
        if missing:
            raise ValueError(f'missing_columns:{",".join(missing)}')
        indexes = {header: index for index, header in enumerate(headers)}
        rows: list[ImportRow] = []
        for row_number, raw in enumerate(values, start=2):
            if not any(value not in (None, '') for value in raw):
                continue
            get = lambda key: raw[indexes[key]] if indexes[key] < len(raw) else None
            booking_date = parse_date(get('date'))
            start = parse_time(get('start_time'))
            end = parse_time(get('end_time'))
            starts_at = datetime.combine(booking_date, start) if booking_date and start else None
            ends_at = datetime.combine(booking_date, end) if booking_date and end else None
            if starts_at and ends_at and ends_at <= starts_at:
                ends_at += timedelta(days=1)
            row = ImportRow(
                row_number=row_number,
                row_id=str(get('row_id') or '').strip() or None,
                branch_name=str(get('branch') or '').strip(),
                room_name=str(get('room') or '').strip(),
                booking_date=booking_date,
                starts_at=starts_at,
                ends_at=ends_at,
                payment_amount_present=parse_amount(get('payment_amount')) is not None,
                payment_method=normalize_name(get('payment_method')),
                fingerprint='',
            )
            rows.append(ImportRow(**{**asdict(row), 'fingerprint': fingerprint(row)}))
        return rows
    finally:
        workbook.close()


def reconcile(rows: list[ImportRow], *, branch_map: dict[str, str], room_map: dict[str, str], required_hours: float, buffer_minutes: int) -> list[RowFinding]:
    findings: list[RowFinding] = []
    by_room: defaultdict[str, list[tuple[ImportRow, RowFinding]]] = defaultdict(list)
    seen_fingerprints: dict[str, int] = {}
    seen_import_row_ids: set[str] = set()
    for row in rows:
        reasons: list[str] = []
        if not row.row_id:
            reasons.append('import_row_id_missing')
        elif row.row_id in seen_import_row_ids:
            reasons.append('duplicate_import_row_id')
        else:
            seen_import_row_ids.add(row.row_id)
        branch_id = branch_map.get(normalize_name(row.branch_name))
        room_key = f'{normalize_name(row.branch_name)}|{normalize_name(row.room_name)}'
        room_id = room_map.get(room_key)
        if not branch_id:
            reasons.append('unknown_branch_mapping')
        if not room_id:
            reasons.append('unknown_room_mapping')
        if row.booking_date is None:
            reasons.append('invalid_date')
        if row.starts_at is None or row.ends_at is None:
            reasons.append('invalid_time')
        elif row.ends_at - row.starts_at != timedelta(hours=required_hours):
            reasons.append('duration_mismatch')
        if not row.payment_amount_present:
            reasons.append('payment_amount_unknown')
        if row.payment_method not in PAYMENT_METHODS:
            reasons.append('payment_method_unknown')
        if row.fingerprint in seen_fingerprints:
            reasons.append('duplicate_row')
        seen_fingerprints[row.fingerprint] = row.row_number
        finding = RowFinding(
            row_number=row.row_number,
            fingerprint=row.fingerprint,
            status='blocked' if reasons else 'candidate',
            reasons=reasons,
            branch_id=branch_id,
            room_id=room_id,
            has_payment_amount=row.payment_amount_present,
            payment_method_known=row.payment_method in PAYMENT_METHODS,
        )
        findings.append(finding)
        if not reasons and room_id and row.starts_at and row.ends_at:
            by_room[room_id].append((row, finding))

    for room_id, room_rows in by_room.items():
        ordered = sorted(room_rows, key=lambda item: item[0].starts_at or datetime.min)
        for index, (row, finding) in enumerate(ordered):
            for other, other_finding in ordered[index + 1:]:
                if not row.starts_at or not row.ends_at or not other.starts_at or not other.ends_at:
                    continue
                occupied_end = row.ends_at + timedelta(minutes=buffer_minutes)
                if other.starts_at < occupied_end and other.ends_at > row.starts_at:
                    finding.reasons.append('overlap')
                    other_finding.reasons.append('overlap')
        for _, finding in room_rows:
            if finding.reasons:
                finding.status = 'blocked'
    return findings


def write_report(path: Path, input_path: Path, findings: list[RowFinding]) -> None:
    counts: defaultdict[str, int] = defaultdict(int)
    for finding in findings:
        counts[finding.status] += 1
    payload = {
        'mode': 'dry_run',
        'input_file': input_path.name,
        'writes_performed': False,
        'summary': dict(sorted(counts.items())),
        'rows': [asdict(finding) for finding in findings],
    }
    path.write_text(json.dumps(payload, indent=2, sort_keys=True) + '\n', encoding='utf-8')


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('xlsx', type=Path)
    parser.add_argument('--report', type=Path, required=True)
    parser.add_argument('--branch-map', type=Path, required=True, help='JSON: normalized branch name -> real branch ID')
    parser.add_argument('--room-map', type=Path, required=True, help='JSON: normalized branch name|room name -> real room ID')
    parser.add_argument('--required-duration-hours', type=float, default=4.0)
    parser.add_argument('--buffer-minutes', type=int, default=0)
    args = parser.parse_args(argv)
    if args.buffer_minutes < 0 or args.buffer_minutes > 240:
        parser.error('--buffer-minutes must be between 0 and 240')
    try:
        branch_map_raw = json.loads(args.branch_map.read_text(encoding='utf-8'))
        room_map_raw = json.loads(args.room_map.read_text(encoding='utf-8'))
        branch_map = {normalize_name(key): str(value) for key, value in branch_map_raw.items()}
        room_map = {normalize_name(key.split('|')[0]) + '|' + normalize_name(key.split('|', 1)[1]): str(value) for key, value in room_map_raw.items() if '|' in key}
        rows = load_rows(args.xlsx)
        findings = reconcile(rows, branch_map=branch_map, room_map=room_map, required_hours=args.required_duration_hours, buffer_minutes=args.buffer_minutes)
        write_report(args.report, args.xlsx, findings)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        print(f'import preparation failed: {exc}', file=sys.stderr)
        return 2
    print(f'dry-run report written: {args.report}')
    print(f'rows analyzed: {len(findings)}')
    print('writes performed: 0')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())

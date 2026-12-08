"""Kazakhstan mobile number validation.

Only numbers that can plausibly receive WhatsApp from a Kazakhstan customer are
accepted: +7 followed by a Kazakhstan mobile prefix and seven digits. The prefix
list is deliberately explicit (Russian +7 9xx, landlines and service ranges are
rejected) and lives in one place so operators can extend it.
"""

from __future__ import annotations

import re

# Kazakhstan mobile network codes (ABC of +7 ABC XXXXXXX).
KZ_MOBILE_PREFIXES = frozenset(
    {
        '700', '701', '702', '705', '706', '707', '708',
        '747',
        '750', '751',
        '760', '761', '762', '763',
        '771', '775', '776', '777', '778',
    }
)

_SEPARATORS = re.compile(r'[\s\-().]')


class InvalidKazakhstanPhone(ValueError):
    pass


def normalize_kz_mobile(raw: str) -> str:
    """Return ``+7XXXXXXXXXX`` or raise :class:`InvalidKazakhstanPhone`."""
    value = _SEPARATORS.sub('', (raw or '').strip())
    if not value or len(value) > 18:
        raise InvalidKazakhstanPhone('empty or too long')
    if value.startswith('+'):
        value = value[1:]
        if not value.startswith('7'):
            raise InvalidKazakhstanPhone('not a +7 number')
        national = value[1:]
    elif value.startswith('8') and len(value) == 11:
        national = value[1:]
    elif value.startswith('7') and len(value) == 11:
        national = value[1:]
    elif len(value) == 10:
        national = value
    else:
        raise InvalidKazakhstanPhone('unrecognised format')
    if not re.fullmatch(r'\d{10}', national):
        raise InvalidKazakhstanPhone('must be 10 digits after +7')
    if national[:3] not in KZ_MOBILE_PREFIXES:
        raise InvalidKazakhstanPhone('not a Kazakhstan mobile prefix')
    return f'+7{national}'


def mask_phone(phone: str) -> str:
    return f'{phone[:2]}***{phone[-2:]}' if len(phone) >= 6 else '***'

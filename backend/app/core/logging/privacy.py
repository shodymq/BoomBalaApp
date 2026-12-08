"""Log hygiene: never write e-mails, phones or other identifiers to logs.

`log_ref` turns an identifier into a short, stable, non-reversible tag so a
support engineer who already knows the e-mail can find the lines (hash it the
same way) while the log itself holds no personal data.
"""

from __future__ import annotations

import hashlib


def log_ref(identifier: str | None) -> str:
    if not identifier:
        return 'unknown'
    digest = hashlib.sha256(identifier.strip().lower().encode('utf-8')).hexdigest()
    return f'ref:{digest[:10]}'

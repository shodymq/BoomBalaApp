"""Deliver mobile leads to the employee CRM (signed webhook, retry, dedup).

Run from the backend directory as a systemd timer or cron every minute:

    python -m scripts.dispatch_lead_outbox --once

or as a long-running loop (default 15 s interval) without --once. Does nothing
until CRM_LEAD_WEBHOOK_URL and CRM_LEAD_WEBHOOK_SECRET (>= 32 chars) are set.
"""

import argparse
import logging
import time

from app.core.database.session import SessionLocal
from app.modules.leads.outbox import dispatch_pending


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('--once', action='store_true')
    parser.add_argument('--interval', type=int, default=15)
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO)
    while True:
        with SessionLocal() as session:
            result = dispatch_pending(session)
        logging.getLogger('lead_outbox').info('lead outbox: %s', result)
        if args.once:
            return
        time.sleep(args.interval)


if __name__ == '__main__':
    main()

"""Deliver mobile leads to the employee CRM (signed webhook, retry, dedup).

    python -m scripts.dispatch_lead_outbox --once          # one batch (systemd timer)
    python -m scripts.dispatch_lead_outbox --check-config  # exit 0 configured, 3 disabled
    python -m scripts.dispatch_lead_outbox --status        # JSON metrics; exit 2 if unhealthy (dead, stuck or stale)
    python -m scripts.dispatch_lead_outbox --requeue-dead [--lead-id ID]

Without --once it loops (default every 15 s). Safe to run in several processes:
rows are claimed with an atomic lease. Does nothing, and reports why, until
CRM_LEAD_WEBHOOK_URL (https in staging/production) and CRM_LEAD_WEBHOOK_SECRET
(>= 32 chars) are set.
"""

import argparse
import json
import logging
import sys
import time

from app.core.config.settings import get_settings
from app.core.database.session import SessionLocal
from app.modules.leads.outbox import config_problem, dispatch_pending, metrics, requeue_dead

STALE_PENDING_SECONDS = 900


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument('--once', action='store_true')
    parser.add_argument('--interval', type=int, default=15)
    parser.add_argument('--check-config', action='store_true')
    parser.add_argument('--status', action='store_true')
    parser.add_argument('--requeue-dead', action='store_true')
    parser.add_argument('--lead-id')
    parser.add_argument('--stale-seconds', type=int, default=STALE_PENDING_SECONDS)
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO)
    log = logging.getLogger('lead_outbox')
    settings = get_settings()
    problem = config_problem(settings)

    if args.check_config:
        print(json.dumps({'enabled': problem is None, 'reason': problem}))
        return 0 if problem is None else 3
    if args.status:
        with SessionLocal() as session:
            data = metrics(session, stuck_attempts=settings.crm_lead_delivery_max_attempts)
        data['delivery_enabled'] = problem is None
        data['delivery_disabled_reason'] = problem
        print(json.dumps(data))
        unhealthy = data['dead'] > 0 or data['stuck'] > 0 or data['oldest_pending_age_seconds'] > args.stale_seconds
        return 2 if unhealthy else 0
    if args.requeue_dead:
        with SessionLocal() as session:
            count = requeue_dead(session, lead_id=args.lead_id)
        log.info('requeued %s dead rows', count)
        return 0
    if problem is not None:
        log.warning('lead outbox delivery disabled: %s (rows stay pending)', problem)
        return 0
    while True:
        with SessionLocal() as session:
            result = dispatch_pending(session)
        log.info('lead outbox: %s', result)
        if args.once:
            return 0
        time.sleep(args.interval)


if __name__ == '__main__':
    sys.exit(main())

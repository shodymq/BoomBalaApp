from datetime import UTC, datetime, timedelta
import json
import unittest

from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.settings import Settings
from app.core.database.session import get_db_session
from app.core.rate_limit.service import reset_rate_limit_state
from app.db.models import Base
from app.db.models.branch import Branch
from app.db.models.lead_delivery_outbox import LeadDeliveryOutbox
from app.main import app
from app.modules.leads.outbox import (
    SendResult,
    dispatch_pending,
    enqueue_redaction,
    sign,
)

SECRET = 'x' * 40
SETTINGS = Settings(
    app_env='test',
    crm_lead_webhook_url='https://crm.example.test/api/inbound/mobile-leads',
    crm_lead_webhook_secret=SECRET,
    crm_lead_delivery_max_attempts=3,
)


class LeadCrmOutboxTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.engine = create_engine(
            'sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool
        )
        cls.SessionLocal = sessionmaker(
            bind=cls.engine, autoflush=False, autocommit=False,
            expire_on_commit=False, class_=Session,
        )
        Base.metadata.create_all(cls.engine)

        def override():
            session = cls.SessionLocal()
            try:
                yield session
            finally:
                session.close()

        app.dependency_overrides[get_db_session] = override
        cls.client = TestClient(app)

    @classmethod
    def tearDownClass(cls) -> None:
        app.dependency_overrides.clear()
        Base.metadata.drop_all(cls.engine)

    def setUp(self) -> None:
        reset_rate_limit_state()
        with self.SessionLocal() as s:
            s.query(LeadDeliveryOutbox).delete()
            if s.get(Branch, 'branch-main') is None:
                s.add(Branch(
                    id='branch-main', slug='branch-main', name='Main', city='Shymkent',
                    address='A', short_label='Main', working_hours='11-23',
                    description='d', phone='+77070000000', whatsapp_phone='+77070000000',
                    hero_image_url=None, gallery_image_urls=[], facilities=[],
                    display_order=1, is_active=True,
                ))
            s.commit()

    def _post_birthday(self, key: str | None = None):
        body = {'name': 'Amina', 'phone': '+77070000000', 'branchId': 'branch-main',
                'preferredDate': '2099-05-15'}
        if key:
            body['idempotencyKey'] = key
        return self.client.post('/api/v1/mobile/leads/birthday', json=body)

    def _rows(self):
        with self.SessionLocal() as s:
            return list(s.scalars(select(LeadDeliveryOutbox)))

    def test_lead_and_outbox_row_are_written_together_once(self) -> None:
        first = self._post_birthday('same-key-0001')
        self._post_birthday('same-key-0001')  # idempotent replay
        self.assertEqual(first.status_code, 201)
        rows = self._rows()
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0].dedup_key, f"created:birthday:{first.json()['requestId']}")
        self.assertEqual(rows[0].payload['phone'], '+77070000000')

    def test_contact_lead_is_enqueued(self) -> None:
        self.client.post('/api/v1/mobile/leads/contact', json={'name': 'Dana', 'phone': '+77070000002', 'message': 'hi'})
        self.assertEqual([r.lead_type for r in self._rows()], ['contact'])

    def test_disabled_without_url_or_short_secret_sends_nothing(self) -> None:
        self._post_birthday()
        calls = []
        with self.SessionLocal() as s:
            for settings in (Settings(app_env='test'),
                             Settings(app_env='test', crm_lead_webhook_url='https://x', crm_lead_webhook_secret='short')):
                result = dispatch_pending(s, settings=settings, sender=lambda *a: calls.append(a))
                self.assertEqual(result['skipped'], 1)
        self.assertEqual(calls, [])
        self.assertEqual(self._rows()[0].status, 'pending')

    def test_signed_delivery_marks_delivered_and_is_not_resent(self) -> None:
        self._post_birthday()
        sent = []

        def sender(url, headers, body, timeout):
            sent.append((url, headers, body))
            return SendResult(status_code=202)

        with self.SessionLocal() as s:
            self.assertEqual(dispatch_pending(s, settings=SETTINGS, sender=sender)['delivered'], 1)
            self.assertEqual(dispatch_pending(s, settings=SETTINGS, sender=sender)['delivered'], 0)
        self.assertEqual(len(sent), 1)
        _, headers, body = sent[0]
        self.assertEqual(headers['Idempotency-Key'], self._rows()[0].dedup_key)
        self.assertEqual(headers['X-BoomBala-Signature'],
                         'v1=' + sign(SECRET, headers['X-BoomBala-Timestamp'], body))
        self.assertEqual(json.loads(body)['event'], 'created')

    def test_5xx_and_network_errors_retry_with_backoff_then_die(self) -> None:
        self._post_birthday()
        now = datetime.now(UTC)
        results = iter([SendResult(503), SendResult(None, 'URLError'), SendResult(500)])
        with self.SessionLocal() as s:
            r1 = dispatch_pending(s, settings=SETTINGS, sender=lambda *a: next(results), now=now)
            self.assertEqual(r1['retry'], 1)
            # not yet due
            self.assertEqual(sum(dispatch_pending(s, settings=SETTINGS, sender=lambda *a: 1/0, now=now).values()), 0)
            now += timedelta(hours=3)
            self.assertEqual(dispatch_pending(s, settings=SETTINGS, sender=lambda *a: next(results), now=now)['retry'], 1)
            now += timedelta(hours=3)
            self.assertEqual(dispatch_pending(s, settings=SETTINGS, sender=lambda *a: next(results), now=now)['dead'], 1)
        self.assertEqual(self._rows()[0].status, 'dead')

    def test_409_duplicate_counts_as_delivered_and_4xx_is_dead(self) -> None:
        self._post_birthday()
        with self.SessionLocal() as s:
            self.assertEqual(dispatch_pending(s, settings=SETTINGS, sender=lambda *a: SendResult(409))['delivered'], 1)
        with self.SessionLocal() as s:
            s.query(LeadDeliveryOutbox).delete()
            s.commit()
        self._post_birthday()
        with self.SessionLocal() as s:
            self.assertEqual(dispatch_pending(s, settings=SETTINGS, sender=lambda *a: SendResult(401))['dead'], 1)

    def test_redaction_event_is_enqueued_once_for_deleted_accounts(self) -> None:
        with self.SessionLocal() as s:
            enqueue_redaction(s, lead_type='birthday', lead_id='abc')
            s.commit()
            enqueue_redaction(s, lead_type='birthday', lead_id='abc')
            s.commit()
        rows = self._rows()
        self.assertEqual([(r.event, r.dedup_key) for r in rows], [('redacted', 'redacted:birthday:abc')])


if __name__ == '__main__':
    unittest.main()

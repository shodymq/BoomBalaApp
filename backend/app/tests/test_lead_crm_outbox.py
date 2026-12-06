from datetime import UTC, datetime, timedelta
import json
import os
import threading
import unittest
from unittest.mock import patch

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
from app.modules.leads import outbox
from app.modules.leads.outbox import (
    SendResult,
    config_problem,
    dispatch_pending,
    enqueue_event,
    enqueue_redaction,
    metrics,
    requeue_dead,
    sign,
    suppress_unsent_created,
)

SECRET = 'x' * 40
URL = 'https://crm.example.test/api/inbound/mobile-leads'
SETTINGS = Settings(
    app_env='test',
    crm_lead_webhook_url=URL,
    crm_lead_webhook_secret=SECRET,
    crm_lead_delivery_max_attempts=3,
)


def duplicate(key: str) -> SendResult:
    return SendResult(409, body=json.dumps({'status': 'duplicate', 'idempotencyKey': key}).encode())


def branch() -> Branch:
    return Branch(
        id='branch-main', slug='branch-main', name='Main', city='Shymkent', address='A',
        short_label='Main', working_hours='11-23', description='d', phone='+77070000000',
        whatsapp_phone='+77070000000', hero_image_url=None, gallery_image_urls=[],
        facilities=[], display_order=1, is_active=True,
    )


class OutboxBase(unittest.TestCase):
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
                s.add(branch())
            s.commit()

    def _post_birthday(self, key: str | None = None):
        body = {'name': 'Amina', 'phone': '+77070000000', 'branchId': 'branch-main',
                'preferredDate': '2099-05-15', 'comment': 'zal'}
        if key:
            body['idempotencyKey'] = key
        return self.client.post('/api/v1/mobile/leads/birthday', json=body)

    def _rows(self):
        with self.SessionLocal() as s:
            return list(s.scalars(select(LeadDeliveryOutbox).order_by(LeadDeliveryOutbox.created_at)))

    def _dispatch(self, sender, **kw):
        with self.SessionLocal() as s:
            return dispatch_pending(s, settings=kw.pop('settings', SETTINGS), sender=sender, **kw)


class EnqueueTests(OutboxBase):
    def test_lead_and_outbox_row_are_written_together_once(self) -> None:
        first = self._post_birthday('same-key-0001')
        self._post_birthday('same-key-0001')
        rows = self._rows()
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0].dedup_key, f"created:birthday:{first.json()['requestId']}")

    def test_payload_is_minimized_no_child_data(self) -> None:
        self._post_birthday()
        payload = self._rows()[0].payload
        self.assertNotIn('childName', payload)
        self.assertNotIn('childBirthDate', payload)
        self.assertEqual(payload['phone'], '+77070000000')

    def test_contact_lead_is_enqueued(self) -> None:
        self.client.post('/api/v1/mobile/leads/contact', json={'name': 'Dana', 'phone': '+77070000002', 'message': 'hi'})
        self.assertEqual([r.lead_type for r in self._rows()], ['contact'])


class ConfigTests(OutboxBase):
    def test_disabled_states_send_nothing_and_say_why(self) -> None:
        self._post_birthday()
        cases = {
            'url_not_set': Settings(app_env='test'),
            'secret_missing_or_short': Settings(app_env='test', crm_lead_webhook_url=URL, crm_lead_webhook_secret='short'),
            'https_required': Settings(app_env='production', crm_lead_webhook_url='http://crm.example.test/x', crm_lead_webhook_secret=SECRET),
            'url_invalid': Settings(app_env='test', crm_lead_webhook_url='ftp://x/y', crm_lead_webhook_secret=SECRET),
        }
        calls = []
        for reason, settings in cases.items():
            self.assertEqual(config_problem(settings), reason)
            result = self._dispatch(lambda *a: calls.append(a), settings=settings)
            self.assertEqual(result['skipped'], 1)
        self.assertEqual(calls, [])
        self.assertEqual(self._rows()[0].status, 'pending')
        self.assertIsNone(config_problem(SETTINGS))


class DeliveryTests(OutboxBase):
    def test_signed_delivery_marks_delivered_and_is_not_resent(self) -> None:
        self._post_birthday()
        sent = []

        def sender(url, headers, body, timeout):
            sent.append((url, headers, body))
            return SendResult(202)

        self.assertEqual(self._dispatch(sender)['delivered'], 1)
        self.assertEqual(self._dispatch(sender)['delivered'], 0)
        self.assertEqual(len(sent), 1)
        _, headers, body = sent[0]
        self.assertEqual(headers['Idempotency-Key'], self._rows()[0].dedup_key)
        self.assertEqual(headers['X-BoomBala-Signature'], 'v1=' + sign(SECRET, headers['X-BoomBala-Timestamp'], body))

    def test_timestamp_is_taken_right_before_each_send(self) -> None:
        for n in range(3):
            self.client.post('/api/v1/mobile/leads/contact', json={'name': 'D', 'phone': '+77070000002', 'message': f'm{n}'})
        ticks = iter(datetime(2030, 1, 1, tzinfo=UTC) + timedelta(seconds=30 * i) for i in range(1000))
        stamps = []
        self._dispatch(lambda u, h, b, t: (stamps.append(int(h['X-BoomBala-Timestamp'])), SendResult(200))[1],
                       clock=lambda: next(ticks))
        self.assertEqual(len(stamps), 3)
        self.assertTrue(stamps[0] < stamps[1] < stamps[2], stamps)

    def test_only_confirmed_duplicate_409_counts_as_delivered(self) -> None:
        self._post_birthday()
        key = self._rows()[0].dedup_key
        for bad in (SendResult(409), SendResult(409, body=b'{"error":"conflict"}'),
                    SendResult(409, body=json.dumps({'status': 'duplicate', 'idempotencyKey': 'other'}).encode())):
            self.assertEqual(self._dispatch(lambda *a, r=bad: r)['dead'], 1)
            self.assertEqual(self._rows()[0].status, 'dead')
            with self.SessionLocal() as s:
                requeue_dead(s)
        self.assertEqual(self._dispatch(lambda *a: duplicate(key))['delivered'], 1)

    def test_redirects_4xx_and_5xx(self) -> None:
        self._post_birthday()
        self.assertEqual(self._dispatch(lambda *a: SendResult(302))['dead'], 1)
        self.assertEqual(self._rows()[0].last_error, 'redirect_refused')
        with self.SessionLocal() as s:
            requeue_dead(s)
        self.assertEqual(self._dispatch(lambda *a: SendResult(401))['dead'], 1)
        with self.SessionLocal() as s:
            requeue_dead(s)
        now = datetime.now(UTC)
        self.assertEqual(self._dispatch(lambda *a: SendResult(503), now=now)['retry'], 1)
        self.assertEqual(sum(self._dispatch(lambda *a: 1 / 0, now=now).values()), 0)  # not due
        now += timedelta(hours=3)
        self.assertEqual(self._dispatch(lambda *a: SendResult(None, 'URLError'), now=now)['retry'], 1)
        now += timedelta(hours=3)
        self.assertEqual(self._dispatch(lambda *a: SendResult(500), now=now)['dead'], 1)

    def test_sender_exception_is_a_retry_not_a_stall(self) -> None:
        self._post_birthday()
        self.assertEqual(self._dispatch(lambda *a: 1 / 0)['retry'], 1)

    def test_crash_after_crm_accepted_before_local_commit_resends_same_key(self) -> None:
        self._post_birthday()
        key = self._rows()[0].dedup_key
        seen = []
        now = datetime.now(UTC)

        def accepted(url, headers, body, timeout):
            seen.append(headers['Idempotency-Key'])
            return SendResult(202)

        with patch.object(outbox, '_finalize', side_effect=SystemExit('crash')):
            with self.assertRaises(SystemExit):
                self._dispatch(accepted, now=now)
        row = self._rows()[0]
        self.assertEqual((row.status, row.attempts), ('pending', 1))  # the lease holds it
        self.assertEqual(sum(self._dispatch(lambda *a: 1 / 0, now=now).values()), 0)  # leased: not re-sent
        later = now + timedelta(seconds=SETTINGS.crm_lead_webhook_timeout_seconds + 120)
        self.assertEqual(self._dispatch(lambda u, h, b, t: (seen.append(h['Idempotency-Key']), duplicate(key))[1], now=later)['delivered'], 1)
        self.assertEqual(seen, [key, key])

    def test_batch_deadline_stops_the_batch(self) -> None:
        for n in range(4):
            self.client.post('/api/v1/mobile/leads/contact', json={'name': 'D', 'phone': '+77070000002', 'message': f'm{n}'})
        result = self._dispatch(lambda *a: SendResult(200), max_batch_seconds=0)
        self.assertEqual(result['delivered'], 0)


class TombstoneTests(OutboxBase):
    def _lead(self):
        self._post_birthday()
        return self._rows()[0]

    def test_redacted_is_terminal_late_created_is_never_sent(self) -> None:
        row = self._lead()
        with self.SessionLocal() as s:
            suppress_unsent_created(s, lead_type='birthday', lead_id=row.lead_id)
            enqueue_redaction(s, lead_type='birthday', lead_id=row.lead_id)
            s.commit()
        sent = []
        self._dispatch(lambda u, h, b, t: (sent.append(json.loads(b)), SendResult(200))[1])
        self.assertEqual([m['event'] for m in sent], ['redacted'])
        self.assertIsNone([r for r in self._rows() if r.event == 'created'][0].payload['phone'])
        # a replayed created for the same lead stays suppressed
        with self.SessionLocal() as s:
            r = s.scalars(select(LeadDeliveryOutbox).where(LeadDeliveryOutbox.event == 'created')).one()
            r.status = 'pending'
            s.commit()
        sent.clear()
        self._dispatch(lambda u, h, b, t: (sent.append(json.loads(b)), SendResult(200))[1])
        self.assertEqual(sent, [])

    def test_redaction_without_suppress_still_cancels_pending_created(self) -> None:
        row = self._lead()
        with self.SessionLocal() as s:
            enqueue_redaction(s, lead_type='birthday', lead_id=row.lead_id)
            s.commit()
        sent = []
        self._dispatch(lambda u, h, b, t: (sent.append(json.loads(b)['event']), SendResult(200))[1])
        self.assertEqual(sent, ['redacted'])

    def test_redacted_waits_while_created_is_in_flight(self) -> None:
        row = self._lead()
        with self.SessionLocal() as s:
            s.query(LeadDeliveryOutbox).filter_by(id=row.id).update(
                {'locked_until': datetime.now(UTC) + timedelta(minutes=2)})
            enqueue_redaction(s, lead_type='birthday', lead_id=row.lead_id)
            s.commit()
        sent = []
        self._dispatch(lambda u, h, b, t: (sent.append(json.loads(b)['event']), SendResult(200))[1])
        self.assertEqual(sent, [])

    def test_deletion_during_send_redacted_follows_created(self) -> None:
        row = self._lead()
        order = []

        def sender(url, headers, body, timeout):
            event = json.loads(body)['event']
            order.append(event)
            if event == 'created':  # account deletion commits while the send is in flight
                with self.SessionLocal() as other:
                    suppress_unsent_created(other, lead_type='birthday', lead_id=row.lead_id)
                    enqueue_redaction(other, lead_type='birthday', lead_id=row.lead_id)
                    other.commit()
            return SendResult(200)

        self._dispatch(sender)
        self.assertEqual(order, ['created'])  # redacted was not sent yet in this batch
        self._dispatch(sender)
        self.assertEqual(order, ['created', 'redacted'])
        created = [r for r in self._rows() if r.event == 'created'][0]
        self.assertEqual(created.status, 'suppressed')
        self.assertIsNone(created.payload['phone'])


class OperatorTests(OutboxBase):
    def test_metrics_and_requeue(self) -> None:
        self._post_birthday()
        self.client.post('/api/v1/mobile/leads/contact', json={'name': 'D', 'phone': '+77070000002', 'message': 'x'})
        self._dispatch(lambda *a: SendResult(500))
        with self.SessionLocal() as s:
            m = metrics(s, now=datetime.now(UTC) + timedelta(hours=1))
        self.assertEqual((m['pending'], m['retrying'], m['dead']), (2, 2, 0))
        self.assertGreaterEqual(m['oldest_pending_age_seconds'], 3600)
        self._dispatch(lambda *a: SendResult(400))
        with self.SessionLocal() as s:
            self.assertEqual(metrics(s)['dead'], 0)  # retry rows are not due yet
        with self.SessionLocal() as s:
            s.query(LeadDeliveryOutbox).update({'status': 'dead'})
            s.commit()
            self.assertEqual(requeue_dead(s), 2)
            self.assertEqual(metrics(s)['pending'], 2)

    def test_script_disabled_and_status_exit_codes(self) -> None:
        import subprocess, sys
        env = {**os.environ, 'APP_ENV': 'test', 'PYTHONPATH': '.',
               'CRM_LEAD_WEBHOOK_URL': '', 'CRM_LEAD_WEBHOOK_SECRET': ''}
        done = subprocess.run([sys.executable, '-m', 'scripts.dispatch_lead_outbox', '--check-config'],
                              env=env, capture_output=True, text=True, cwd=os.path.join(os.path.dirname(__file__), '..', '..'))
        self.assertEqual(done.returncode, 3, done.stderr)
        self.assertIn('url_not_set', done.stdout)


@unittest.skipUnless(os.getenv('BIRTHDAY_LEAD_POSTGRES_URL'), 'BIRTHDAY_LEAD_POSTGRES_URL is not configured')
class PostgresConcurrencyTests(unittest.TestCase):
    """Two real dispatchers against PostgreSQL never send the same row twice."""

    def test_concurrent_dispatchers_send_each_row_once(self) -> None:
        engine = create_engine(os.environ['BIRTHDAY_LEAD_POSTGRES_URL'])
        Base.metadata.create_all(engine, tables=[LeadDeliveryOutbox.__table__])
        factory = sessionmaker(bind=engine, expire_on_commit=False)
        with factory() as s:
            s.query(LeadDeliveryOutbox).delete()
            for n in range(40):
                enqueue_event(s, lead_type='contact', lead_id=f'pgc{n:03d}', event='created', payload={'phone': '+7'})
            s.commit()
        sent: list[str] = []
        lock = threading.Lock()

        def sender(url, headers, body, timeout):
            with lock:
                sent.append(headers['Idempotency-Key'])
            return SendResult(200)

        def worker() -> None:
            for _ in range(6):
                with factory() as session:
                    dispatch_pending(session, settings=SETTINGS, sender=sender, batch_size=10)

        threads = [threading.Thread(target=worker) for _ in range(4)]
        [t.start() for t in threads]
        [t.join() for t in threads]
        self.assertEqual(len(sent), 40)
        self.assertEqual(len(set(sent)), 40)
        with factory() as s:
            self.assertEqual(s.query(LeadDeliveryOutbox).filter_by(status='delivered').count(), 40)
            s.query(LeadDeliveryOutbox).delete()
            s.commit()


if __name__ == '__main__':
    unittest.main()

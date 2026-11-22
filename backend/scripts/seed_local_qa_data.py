"""Synthetic data for LOCAL visual QA only (never production).

Creates one synthetic parent, two children, one paid test order with two issued
tickets, a published promotion and a package, in an isolated local database.
Refuses to run unless APP_ENV is development/test AND DATABASE_URL points at a
loopback host. It never touches an existing user (it exits if the phone exists).

    cd backend
    APP_ENV=development DATABASE_URL=postgresql+psycopg://qa@127.0.0.1:54390/dev_login_qa \
      JWT_SECRET_KEY=<local-random> PYTHONPATH=. python scripts/seed_local_qa_data.py

Then issue a one-time dev-login credential (docs/architecture/DEV_LOGIN_LOCAL_V1.md).
"""
from __future__ import annotations

import os
import sys
from urllib.parse import urlparse

_env = os.environ.get('APP_ENV', '')
_host = (urlparse(os.environ.get('DATABASE_URL', '')).hostname or '').lower()
if _env not in {'development', 'test'} or _host not in {'127.0.0.1', 'localhost', '::1'}:
    print('Refusing: needs APP_ENV=development|test and a loopback DATABASE_URL.', file=sys.stderr)
    raise SystemExit(2)

from datetime import date, datetime, timedelta, UTC
import app.db.models as m  # noqa: F401  (registers all models)
from app.db.models.base import Base
from app.core.database.session import SessionLocal
from app.db.models.branch import Branch
from app.db.models.mobile_user import MobileUser
from app.db.models.mobile_child import MobileChild
from app.db.models.mobile_payment import MobilePayment
from app.db.models.issued_ticket import IssuedTicket
from app.db.models.promotion import Promotion
from app.db.models.promotion_branch import PromotionBranch
from app.db.models.birthday_package import BirthdayPackage
from app.db.models.branch_ticket_item import BranchTicketItem

PHONE = '+77000000001'
with SessionLocal() as s:
    if s.query(MobileUser).filter_by(phone=PHONE).first():
        print('already seeded'); raise SystemExit(0)
    b = Branch(slug='qa-branch', name='Boom Bala QA (тестовый филиал)', city='QA City',
               address='Тестовый адрес, 1', short_label='QA', working_hours='Ежедневно 10:00 - 22:00',
               description='Синтетический филиал для локальной проверки интерфейса.',
               phone='+77000000000', whatsapp_phone='+77000000000')
    s.add(b); s.flush()
    ti = BranchTicketItem(branch_id=b.id, title='Тестовый детский билет'); s.add(ti); s.flush()
    u = MobileUser(phone=PHONE, first_name='Тест', last_name='Родитель',
                   onboarding_completed_at=datetime.now(UTC), privacy_consent_at=datetime.now(UTC),
                   privacy_consent_version='qa')
    s.add(u); s.flush()
    today = date.today()
    s.add_all([
        MobileChild(user_id=u.id, name='Тест Алина', birth_date=today.replace(year=today.year-6) + timedelta(days=19), gender='female'),
        MobileChild(user_id=u.id, name='Тест Нұрсұлтан', birth_date=today.replace(year=today.year-9) - timedelta(days=100), gender='male'),
    ])
    pay = MobilePayment(mobile_user_id=u.id, branch_id=b.id, payable_entity_type='ticket_order',
                        payable_entity_id='qa', local_order_id='qa-order-1', idempotency_key='qa-idem-1',
                        amount_tenge=7400, quantity=2)
    for k in ('status',):
        if hasattr(pay, k): setattr(pay, k, 'paid')
    s.add(pay); s.flush()
    for i, d in enumerate([today + timedelta(days=3), today + timedelta(days=10)]):
        s.add(IssuedTicket(mobile_payment_id=pay.id, ticket_number=f'QA-000{i+1}', ticket_item_id=ti.id,
                           title_snapshot='Тестовый детский билет', price_tenge=3700, branch_id=b.id,
                           visit_date=d, line_index=i, status='issued'))
    p = Promotion(title='Тестовая акция QA', description='Синтетическое предложение для проверки карточек и переносов длинного текста.',
                  badge_label='QA', cta_label='Подробнее', is_published=True)
    s.add(p); s.flush(); s.add(PromotionBranch(promotion_id=p.id, branch_id=b.id))
    s.add(BirthdayPackage(branch_id=b.id, slug='qa-package', name='Тестовый пакет QA', price_from=10000,
                          price_label='от 10 000 тг', guest_capacity_label='до 10 детей',
                          description='Синтетический пакет для проверки карточек.'))
    s.commit()
    print('seeded user', u.id, 'branch', b.id)

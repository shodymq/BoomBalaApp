# App-side AS-IS для N07 (BoomBalaApp)

**Статус:** черновик аналитического документа, не архитектурное решение. Решение по N07 принимают владелец проекта и Tech Lead вместе с агентом сайта.
**Проанализированный SHA:** `origin/main` = `9b65ae5` (2026-10-26). Ветки PR учтены отдельно (раздел 9).
**Охват:** только репозиторий `BoomBalaApp`. Модель сайта `boombala` (`platform/`, bookings, CRM) описана только по ссылкам из roadmap; её код здесь не проверен.

Легенда статусов: **DONE** (есть код и тест, проверен локально), **PARTIAL**, **MOCK/SEED** (фиктивные или seed-данные), **MISSING**, **BLOCKER**.

---

## 1. Что проверено и как

- Backend: `backend/app/api/router.py`, `backend/app/db/models/*.py` (50 миграций в `backend/alembic/versions`).
- Тесты: backend `unittest discover` (464 теста, см. раздел 8).
- Flutter: `mobile_app/lib/app/*` и `mobile_app/lib/features/*`.
- Admin: `admin_panel` (Vue).

---

## 2. Модели данных (backend/app/db/models)

| Сущность | Модель / таблица | Назначение | Статус |
|---|---|---|---|
| Родитель (mobile) | `mobile_user.py` / `MobileUser` | Идентичность родителя; есть поля согласий/онбординга | DONE (код), production-идентичность = BLOCKER (см. OTP) |
| Сессия mobile | `mobile_session.py` / `MobileSession` | refresh-токены, ротация | DONE (тесты `test_mobile_auth_postgres` проходят с `OTP_POSTGRES_URL`) |
| Ребёнок | `mobile_child.py` / `MobileChild` | Дети семьи, CRUD через `/mobile/me/children` | PARTIAL: нет связи с CRM-контактами сайта |
| OTP-челлендж | `mobile_otp_challenge.py` | Одноразовые коды, TTL, попытки | PARTIAL: `otp_mock_mode` по умолчанию **True** в `settings.py:23` |
| Устройство push | `mobile_notification_device.py` | device token | DONE (есть concurrency-тест) |
| Уведомления | `mobile_notification.py` | история уведомлений | DONE (код) |
| Заявка на праздник | `birthday_request.py` / `BirthdayRequest` | Заявка родителя (`POST /mobile/requests/birthday`) | PARTIAL: идемпотентность по `uq_birthday_requests_user_idempotency` есть, но см. CI-лог про дубликат ключа |
| Лид (праздник / контакт) | `contact_lead.py`, роуты `/leads/contact`, `/leads/birthday` | Публичные лиды | PARTIAL: дублирует сущность заявки сайта (N11) |
| Пакеты праздников | `birthday_package.py` | Прайс пакетов | PARTIAL: источник отличен от сайта (N10) |
| Филиалы | `branch.py`, `branch_rule.py`, `branch_pricing_profile.py`, `branch_tariff.py`, `branch_menu_*`, `branch_ticket_*` | Филиалы, тарифы, меню | PARTIAL: сверка с `src/data` сайта не проведена |
| Акции / новости / контент | `promotion.py`, `promotion_branch.py`, `news.py`, `news_event.py`, `content_block.py`, `faq_entry.py` | Контент | DONE (код) / источник отличен от сайта |
| Абонементы | `pass_plan.py`, `customer_pass.py`, `pass_redemption.py` | Платные пассы | **Платные — выключить по N09**, сейчас доступны через Freedom |
| Билеты | `issued_ticket.py`, `ticket_redemption.py` | Выданные билеты, погашение | Dormant по решению V1 (не удалять) |
| Визиты | `visit.py` | Факт посещения | DONE (код); **не путать с QR-согласием** |
| Лояльность | `loyalty_account.py`, `loyalty_rule.py`, `loyalty_settings.py`, `loyalty_transaction.py` | Денежный/баллный контур | PARTIAL, относится к N20/N21, не V1 |
| Платёж mobile | `mobile_payment.py`, `mobile_payment_callback.py` | Платёжные записи и callback | Dormant, см. раздел 5 |
| Push-кампании | `push_campaign*.py`, `lifecycle_journey_execution.py`, `birthday_reminder.py`, `birthday_revenue_cycle.py` | Маркетинговые пуши | PARTIAL, вне V1 по roadmap (N21c) |
| Admin | `admin_user.py`, `admin_session.py`, `auth_throttle_state.py` | Админы, сессии, rate limit | DONE (код), MFA — **MISSING** |

**Семьи и телефоны.** Отдельной сущности «семья» нет. Родитель = `MobileUser`, дети = `MobileChild` с внешним ключом на `MobileUser`. Верифицированный телефон хранится на `MobileUser`. Связи «два родителя с одним ребёнком» нет. Контактов без верификации (как у сайта) в App-модели нет, поэтому риск ошибочного слияния здесь прямой только через сайт (N13).

---

## 3. Birthday booking (App-side)

- Заявка родителя: `POST /mobile/requests/birthday` (`birthday_requests/router.py`).
- Лид с публичной формы: `POST /leads/birthday` (`leads/router.py`).
- Менеджер: `GET /admin/leads/birthday/operations-summary`, `PATCH /admin/leads/{id}/birthday`, `PATCH /admin/leads/{id}/status`.
- Пакеты: `/admin/birthday-packages` (CRUD), `/mobile/birthday-packages`.

**Что проверено:** тесты birthday_lead проходят (PostgreSQL concurrency-тесты требуют `BIRTHDAY_LEAD_POSTGRES_URL`, в CI настроены).
**Что НЕ доказано:**
- Календарь свободных слотов и room/slot reservation в App **не найдены**. Есть отдельная ветка `codex/birthday-booking-v1` с миграцией `20261019_0050_birthday_booking_slots` (не в main, не проверена в этом документе).
- Единственного источника заявки (сайт + App) нет: App и сайт пишут в разные таблицы. Это N11/N12.
- В логе CI видно `duplicate key ... uq_birthday_requests_user_idempotency` при тестах. Это ожидаемая ошибка теста на идемпотентность, но подтвердить по коду это не сделано.

**Статус:** PARTIAL. Календарь доступности — **MISSING** в main.

---

## 4. Платежи (inventory, без изменения кода)

Цель этого раздела — только инвентаризация для N09. **Новые платежи V1 не создаются.** Отключение — отдельный PR N09 после согласования.

| Маршрут | Метод | Кто вызывает | Что делает |
|---|---|---|---|
| `/mobile/payments/quote` | POST | mobile | котировка |
| `/mobile/payments/init` | POST | mobile | инициация платежа |
| `/mobile/payments/freedom/quote` | POST | mobile | котировка Freedom |
| `/mobile/payments/freedom/init` | POST | mobile | инициация Freedom (создаёт платёж у провайдера) |
| `/mobile/passes/freedom/quote` | POST | mobile | котировка абонемента |
| `/mobile/passes/freedom/init` | POST | mobile | инициация оплаты абонемента |
| `/mobile/payments/{payment_id}` | GET | mobile | статус |
| `/mobile/tickets/purchases`, `/mobile/tickets`, `/mobile/tickets/{id}`, `/mobile/tickets/{id}/qr` | GET | mobile | билеты (dormant) |
| `/public/payments/freedom/result` | POST | провайдер callback | результат Freedom |
| `/public/payments/kaspi` | GET, POST | провайдер | Kaspi (проверка, платёж) |
| `/admin/tickets/redeem*`, `/admin/passes/redeem-manual` | POST | admin | погашение (оставить для уже выданного) |

**Server-side gate: отсутствует.** Поиск по `backend/app` (settings и модули) не нашёл флага вида `payments_enabled`. Значит, сейчас **создать новый платёж может любой старый клиент напрямую по API**. Это прямо противоречит требованию roadmap (N09).

Настройки провайдеров: `freedompay_*`, `kaspi_*`, `payment_provider` в `settings.py:45-60`. `freedompay_mock_mode` запрещён в staging/production (`freedompay_client.py:40-45`), но реальные значения secret в этом документе не фиксируются.

**Flutter.** Вызовы оплаты: `features/passes/data/api_pass_repository.dart`, `features/tickets/data/api_ticket_purchase_repository.dart`, экраны `pass_purchase_flow_sheet.dart`, `ticket_purchase_flow_sheet.dart`, `payment_return_coordinator.dart`, `home_page.dart`. Это надо скрыть в N09. В ветке PR #6 (`LocalV1FixtureDataSource`) платёжные экраны не выбраны по умолчанию, но в legacy-режиме остаются.

---

## 5. Consent (согласия)

- Регистрация в onboarding: `mobile_onboarding/router.py` `/mobile/onboarding/complete`. Модель: `MobileUser`.
- QR-форма согласия на сайте (`/consent`) — в `boombala`, не проверена здесь.
- В App **нет** истории версий документов согласия, нет отзыва, нет удаления аккаунта через API в основном потоке (единственный DELETE в `mobile_profile/router.py:80` — это `/me/avatar`; эндпоинта удаления аккаунта нет). Статус: **MISSING** (N13).
- Правило roadmap: QR согласия ≠ билет ≠ визит. В App визит создаётся только `Visit` по данным персонала.

---

## 6. API (mobile / admin / public)

Префиксы из `api/router.py`: `/mobile/auth`, `/mobile`, `/mobile/onboarding`, `/admin/auth`, `/admin`, `/public`.

Ключевые mobile-роуты: `/mobile/auth/register`, `/login`, `/clerk/exchange`, `/request-otp`, `/verify-otp`, `/refresh`, `/current-user`, `/me`, `/logout`; `/mobile/me/children`; `/mobile/me`, `/me/qr`, `/me/avatar`, `/me/requests`; `/mobile/requests/birthday`; `/mobile/branches`, `/birthday-packages`, `/promotions`, `/news`, `/content`; `/mobile/leads/contact`, `/mobile/leads/birthday`; `/mobile/passes`, `/mobile/loyalty`, `/mobile/notifications`.

Admin: `/admin/leads`, `/admin/customers`, `/admin/tickets/*`, `/admin/passes/*`, `/admin/push-campaigns/*`, `/admin/birthday-packages`, `/admin/branches`, `/admin/promotions`, `/admin/news`, `/admin/content`, `/admin/staff`, `/admin/dashboard`, `/admin/reconciliation`, `/admin/loyalty`.

**Auth:**
- Mobile: `/mobile/auth/request-otp` + `verify-otp` существуют. Но README backend описывает deployed как Clerk social (Google/Apple), и `otp_mock_mode=True` по умолчанию. Production SMS **не подтверждён** → **BLOCKER N08**.
- Admin: логин, refresh, current-user. MFA **MISSING**.

**Ошибки:** единый error-формат не проверен.

---

## 7. Миграции

- 50 файлов в `backend/alembic/versions`, последняя `20261003_0049_kaspi_provider_reference.py` (в main).
- В ветке `codex/birthday-booking-v1` есть `20261019_0050_birthday_booking_slots.py` (другой номер 0050; при слиянии конфликт revision-цепочки, нужна ревизия).
- Миграции append-only по правилам roadmap. Не переписывать применённые.

---

## 8. Тесты и CI (проверено локально)

| Ветка | Backend | Admin build | Admin paths | Flutter analyze | Flutter test |
|---|---|---|---|---|---|
| `main` 9b65ae5 | 464 run, **2 FAIL** (reactivation, date-dependent) | OK | (нет скрипта; на main 9 проблем) | **20 issues** (exit 1) | OK |
| PR #1 `api-prefix-fix` | 464, **2 FAIL** | OK | OK | не запускался (CI: fail) | — |
| PR #2 `reactivation-tests` | 464, **OK** (skipped 12) | — | — | CI: fail (analyzer) | — |
| PR #3 `analyze-clean` | 464, **2 FAIL** | — | — | **OK** | OK (209) |
| PR #5 `integration/baseline-v1` | 464, **OK** (skipped 12) | — | — | **OK** | OK (214) |
| PR #6 `flutter-v1/nav-home` | (backend как PR #5) | — | — | **OK** | OK (231) |
| PR #7 `ao/n05-ci-guards` | 464, **OK** (skipped 5) | OK | OK | (без изменений, как PR #5) | (как PR #5) |

Заметки:
- Локальный Flutter 3.44.3 даёт на main 20 issues, CI-лог ранее — 23. Версии отличаются, поэтому CI — источник истины.
- Пропущенные backend-тесты: `KASPI`, `PASS`, `RATE_LIMIT_REDIS` и др. не сконфигурированы. Общая БД для всех proof-тестов ломает `test_mobile_freedom_payments` (54 ERROR). Значит, каждому proof нужна отдельная БД.
- Android: `flutter doctor` показывает `Android license status unknown` → сборка APK не выполнена, нужно разрешение владельца на принятие лицензий SDK.
- iOS simulator build PR #6 (`flutter build ios --simulator --no-codesign --debug`): **OK** (115 с). Android APK не собирался: нужны лицензии SDK (`flutter doctor`).

---

## 9. PR-ветки и их состояние (на 2026-10-26)

| PR | Ветка | База | Вывод |
|---|---|---|---|
| #1 | `ao/push-campaign-prefix/api-prefix-fix` | main (старая) | Фикс нужен, но **удаляет `roadmap.md`**. Не мержить как есть. Перенесено в #7 |
| #2 | `ao/reactivation-tests/root` | main (старая) | Только test-файл; **удаляет `roadmap.md`**. Содержится в #5 |
| #3 | `ao/flutter-analyze-fix/analyze-clean` | main (старая) | Не проходит backend (reactivation). Содержится в #5 |
| #5 | `integration/baseline-v1` | main | Единственный зелёный backend+mobile интеграционный baseline (CI success на 10:51) |
| #6 | `ao/flutter-v1/nav-home` | integration/baseline-v1 | Зависит от #5; **CI не запускался** (workflow ограничен base=main, исправлено в #7) |
| #7 | `ao/n05-ci-guards` | integration/baseline-v1 | Новый PR N05: admin-fix без удаления roadmap, path-check, CI для integration/**, proof-URL |

Рекомендуемый порядок: **#7 → #5 → (перебазировать #6 на main) → закрыть #1/#2/#3 как superseded.** Закрытие — только по решению владельца.

---

## 10. MOCK / PARTIAL / DONE (сводка App)

| Функция | Статус |
|---|---|
| Регистрация/вход Clerk Google/Apple | DONE (код) / production не проверен |
| Phone OTP | PARTIAL, mock по умолчанию → BLOCKER N08 |
| Дети семьи (CRUD) | DONE |
| Онбординг / согласие | PARTIAL |
| Заявка на праздник | PARTIAL |
| Календарь свободных слотов | MISSING в main |
| Пакеты праздников | PARTIAL (отдельный источник) |
| Филиалы, акции, новости | PARTIAL (отдельный источник) |
| Платежи (Freedom/Kaspi) | PARTIAL, **нет server-side gate** → N09 |
| Абонементы (платные) | PARTIAL, должны быть выключены |
| Билеты | Dormant |
| Визиты (персонал) | DONE (код) |
| Лояльность / бонусы | PARTIAL, вне V1 |
| Push | PARTIAL, вне V1 |
| Admin: lead inbox | PARTIAL |
| Admin: MFA, owner dashboard без fake revenue | MISSING |
| Flutter V1 root (PR #6) | **MOCK/SEED**: `LocalV1FixtureDataSource` |

---

## 11. Предложение технического контракта с сайтом (не реализовано)

Принцип: **один writer на сущность**. App и сайт не создают заявки и брони независимо.

1. **Заявка/лид:** единый endpoint приёма заявок (владелец — FastAPI, если N07 выберет его) с `Idempotency-Key`. Сайт и App отправляют туда же. Таблица `BirthdayRequest` / `ContactLead` — одна.
2. **Календарь доступности:** read-only endpoint `GET /public/availability?branch=&date_from=&date_to=` (без ПДн). При ошибке БД — **fail-closed**: возвращать `unavailable`, а не «свободно».
3. **Бронь:** только менеджер подтверждает `date+branch+room+slot` в одной админке. Заявка от родителя не блокирует слот.
4. **Каталог / цены / акции:** один источник (БД), сайт и App читают из public API. JSON-seed в `src/data` сайта — deprecated после сверки.
5. **Версия контракта:** `/api/v1` с `Idempotency-Key`, error envelope `{code, message, request_id}`. Таймзона `Asia/Almaty`.
6. **Не делать:** второй источник заявок, прямой запись сайта в таблицы App, dual-write.

---

## 12. Решение по V1 (зафиксировано)

**V1 не создаёт новых онлайн-платежей.** Это требование roadmap (N09). Отключение на сервере — отдельный PR N09 после согласования владельца. Пока этот документ **только исследует** payment routes (раздел 4) и не меняет код.

---

## 11б. Риск, найденный в PR #6 (fixture UI)

- `mobile_app/lib/app/app.dart:84` и `:207`: `AppEnvironment.useV1Root` возвращает `true`, если `releaseMode` **или** `MOBILE_LEGACY_UI` не задан. Значит, **в любой сборке без флага** V1 root открывается по умолчанию.
- `LocalV1FixtureDataSource` (`v1_fixture_data_source.dart`) отдаёт **фиктивные данные**: профиль «Семья Boom Bala», телефон `+7 700 000 00 00`, фиксированную заявку «Алина / MAGIC PARTY» и seed-пакеты.
- В UI нет явной пометки «демо-данные». Заголовок PR честный («fixture navigation»), но продукт выглядит как интеграция.
- Требуется до merge: (а) либо гейт `MOBILE_V1_FIXTURES`, выключенный по умолчанию в release; (б) либо явный баннер «демо»; (в) тест, что release-сборка не использует fixture source.

---

## 13. Открытые вопросы к агенту сайта (boombala)

1. Какая таблица на сайте является источником заявки праздника и lead-ов? Как их ID маппятся на `BirthdayRequest` / `ContactLead`?
2. Есть ли у сайта `bookings` с room/slot reservation и DB unique? Совпадает ли ключ с веткой `codex/birthday-booking-v1` (branch + room identity)?
3. Какой источник цен и пакетов фактически используется на сайте (`src/data` или БД)?
4. Где сейчас хранится согласие QR (`/consent`) и какая версия документа записывается? Нужен ли перенос в App?
5. Кто владеет `contacts` и verified-телефонами: сайт (`platform/004_crm.sql`) или App (`MobileUser`)?
6. Кто будет writer для `Visit` и attendance: сайт или App?
7. Какая admin-панель остаётся (N14): Vue `admin_panel` или Next.js `platform/(admin)`?
8. Есть ли на сайте платёжные вызовы или упоминания онлайн-оплаты, которые надо убрать (N15)?
9. Какой провайдер SMS будет для Kazakhstan (N08), и что будет на стороне сайта для регистрации по телефону?

---

## 14. Следующий рекомендуемый PR

- **N09 (отдельно, после согласования):** server-side gate для всех payment init routes + негативные тесты. Не сейчас.
- **N07 (следующий документ):** таблица «один writer на сущность» после ответов агента сайта на раздел 13.
- **N05:** PR #7 после зелёного CI → merge в `integration/baseline-v1` (по решению владельца), затем #5 в main.

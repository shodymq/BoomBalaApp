# BOOM BALA — MASTER ROADMAP

**Версия:** 1.0  
**Дата фиксации:** 2026-10-26  
**Статус:** рабочий план проекта, а не доказательство production-готовности  
**Ответственный за приоритеты и выпуск:** владелец продукта / Tech Lead  
**Репозитории:**
- Mobile + FastAPI + Vue Admin: https://github.com/shodymq/BoomBalaApp
- Public Next.js website + Next.js Platform/CRM: https://github.com/shodymq/boombala
- Старый StarKids: архивный источник, НЕ место новой разработки.

**Проверенная GitHub-база на дату документа:**
- BoomBalaApp/main: 0e5e3ec8719c3c6d93d96a9da61f7c5d4039b91e
- BoomBalaApp/codex/birthday-booking-v1: 13b15d7674178b43ea80eec7f864237c455917a9
- boombala/main: d5a16176df2a129a88e02509edce615b3017ff16
- Эти SHA — точка отсчёта, НЕ вечная текущая версия. Перед каждым аудитом повторно получать HEAD.

---

## 0. ГЛАВНОЕ РЕШЕНИЕ

**Boom Bala V1 — семейное приложение + сайт + единая рабочая CRM + календарь праздников, БЕЗ онлайн-платежей.**

Причина отключения: владелец детского центра не готов доверить новому приложению проведение денежных операций и принимать связанные с ними риски. Это продуктовое ограничение релиза. Не пытаться обойти его интеграцией другого провайдера.

**Что V1 обязана обеспечивать:**
1. Родитель безопасно регистрируется **по номеру телефона** и видит свой семейный профиль.
2. Родитель получает актуальные цены, информацию о центре, акции и мероприятия.
3. На сайте и в приложении видит **реальный календарь свободных дат/слотов праздников**.
4. Оставляет заявку на праздник без онлайн-депозита; менеджер подтверждает бронь в единой админке.
5. Сайт и приложение используют согласованные данные и один авторитетный источник для заявок/броней.
6. Персонал работает в **одной** рабочей админке; нет параллельных конкурентных операций.
7. Новые онлайн-платежи запрещены на сервере даже для старых мобильных клиентов.
8. QR-форма согласия с правилами сохраняется. **QR согласия ≠ билет ≠ доказательство оплаты ≠ автоматический визит.**
9. Продукт безопасно развёрнут, мониторится, резервируется, можно выполнить откат.

**Бонусы:** владелец готов, но нет подтверждённого платежа от приложения и согласованного кассового процесса. Поэтому рекомендован MVP: **разовая приветственная выгода/купон после подтверждения телефона**, погашаемая сотрудником в админке и отражаемая в кассе. Полноценный денежный бонусный кошелёк, начисление за чек и списания по покупкам включаются **только после** правил кассового учёта, защиты от двойного списания, обучения сотрудников и сверки. Бонусы не являются блокером V1: при неготовности кассы V1 выходит без денежных бонусов, затем V1.1.

**Не делаем ради масштаба:** новые микросервисы, Kafka, event bus, отдельный BI warehouse, AI-рекомендации, заказы кафе, платные абонементы, динамическое ценообразование и сложные loyalty tiers.

---

## 1. ПОДТВЕРЖДЁННЫЕ РЕШЕНИЯ ВЛАДЕЛЬЦА ПРОЕКТА

| Тема | Решение | Следствие |
|---|---|---|
| VPS | Апгрейд до 8 ГБ RAM сделан; SSH работает; backup выполнен | Проверить фактические RAM/backup/restore на сервере, не считать слова доказательством восстановления |
| CRM сайта | Пока не используется сотрудниками | Можно спланировать cutover до операционного внедрения, но отдельно проверить наличие реальных данных |
| Дедлайн | По готовности, жёсткой даты нет | Выпуск по quality gates, без произвольной даты |
| Авторизация родителей | **Номер телефона** | Production SMS/phone OTP — самостоятельный BLOCKER |
| Календарь праздников | **Нужен родителю уже в V1** | Read-only availability + заявка; бронь фиксирует менеджер |
| QR | Важна действующая QR-регистрация согласия/правил | Сохранить поток и раздельные счётчики регистраций/входов |
| Лояльность | Владелец открыт к бонусам | До обещания номинала согласовать кассовое списание и антифрод |
| Агенты | Оба имеют возможность работать с двумя кодовыми базами и VPS | Разделить ownership, общий design contract, запрет конкурирующих production-правок |

**Внешние бизнес-решения, не подменяемые кодом:** условия бонусов, реальные цены и расписание, кто подтверждает бронь, юридически утверждённые документы, провайдер SMS, политика хранения персональных данных, разрешение на публикацию.

---

## 2. ПРОДУКТОВЫЕ ЦЕЛИ И ОЦЕНКА ПОЛЕЗНОСТИ

Система должна улучшать хотя бы один из показателей:
- количество заявок на праздники;
- конверсия заявка → подтверждённая бронь;
- скорость первого ответа менеджера;
- повторные подтверждённые посещения;
- средний чек/выручка — только при достоверных кассовых данных;
- уменьшение потерь заявок, дублей, двойных броней и операционных ошибок.

**Главный flow V1:**
Сайт/приложение → календарь свободных слотов → заявка → общая CRM → менеджер → подтверждённая бронь → клиент получает понятный статус/контакт.

**Параллельный flow:**
Номер телефона → реальный OTP → подтверждённый аккаунт → родитель/дети → персональные предложения → повторный интерес.

**QR flow в V1:**
QR-плакат → открытая форма согласия и правил → версия документа + согласие → регистрация. Опциональное последующее подтверждение факта входа сотрудником — отдельное событие. Только отметка персонала может считаться attendance, не самостоятельная регистрация.

**Бывший платежный flow сохраняем в коде как dormant:** Payment → IssuedTicket → Signed QR → Redemption → Visit; не переносить логику в новую CRM и не маскировать неподтверждённый QR под билет.

---

## 3. STATUS, ПРИОРИТЕТЫ, DEFINITION OF DONE

**Статусы кода:** DONE (проверен E2E), PARTIAL, MOCK/SEED, PLACEHOLDER, MISSING, REWORK, REMOVE, BLOCKED. «Есть файл» ≠ «работает» ≠ «включено в production».

**Приоритеты:**
- **BLOCKER:** без этого нельзя проводить безопасный cutover или выпуск.
- **P0:** минимально необходимое для V1.
- **P1:** бизнес-выгода после V1 или при готовых операциях.
- **P2:** позже при доказанном спросе.
- **LATER:** пока выключено.

Каждый этап считается DONE только при наличии: ответственного; ссылки на PR и SHA; тестов/логов; результата проверки на staging; подтверждённого rollback (когда меняется инфраструктура или схема); явного решения о переходе. Ниже «DONE со слов владельца» означает административно выполненный шаг без независимой live-проверки.

**Режим работы Git:**
- BoomBalaApp/main — базовая ветка; PR из коротких веток.
- boombala/main — отдельный репозиторий до архитектурного решения; не сливать каталоги ради организационного удобства.
- Один PR = одна связанная цель, без массовой реорганизации.
- Перед аудитом свежий HEAD и SHA двух репозиториев.
- Production deploy и миграции только после ручного approval и проверенного backup.
- Не использовать реальные персональные данные в staging.
- Еженедельно обновлять раздел «Фактический статус» и текущую цель.

---

## 4. ФАКТИЧЕСКИЙ СТАТУС НА 2026-10-26

| ID | Задача | Статус | Свидетельство / ограничение |
|---|---|---|---|
| N01 | Backup VPS и PostgreSQL | DONE (со слов владельца) | Проверка восстановления и внешней копии ещё обязательна |
| N02 | SSH + passphrase/аварийный доступ | DONE (со слов владельца) | Не передавать приватный ключ или passphrase агентам/в чат |
| N03 | Апгрейд VPS до 8 ГБ RAM | DONE (со слов владельца) | Подтвердить free -h, сервисы и фактическую нагрузку |
| N04 | Инвентаризация production VPS/CRM | TODO | Нужен read-only аудит агента сайта |
| N05 | Стабильный CI и управление PR | PARTIAL | GitHub Actions в новом репо уже запускаются; есть успешные и неуспешные PR runs, зелёный main не доказан |
| N06 | Изолированный staging | TODO | Нельзя задеть production |
| N07 | Архитектурное решение / владелец каждой сущности | TODO | FastAPI — кандидат, не финальный вердикт |
| N08 | Production phone OTP | BLOCKER | Current backend/README.md описывает Clerk Google/Apple для deployed, local OTP — только development |
| N09 | Server-side stop онлайн-оплаты | TODO | UI-only hide недостаточен |
| N10 | Единые филиалы, цены, контент | TODO | Есть разные источники и seed |
| N11 | Unified Leads/CRM | TODO | Код в обоих backend существует, единая запись не доказана |
| N12 | Календарь и брони | PARTIAL | Next.js Platform booking и отдельная ветка FastAPI booking |
| N13 | Данные семей, контакты, юридические согласия | TODO | Разные ID/схемы и разные правила доверия телефону |
| N14 | Одна admin panel | TODO | Выбрать одну из существующих |
| N15 | Подключение сайта к общему backend | TODO | Тестировать сохранность SEO и формы |
| N16 | Flutter V1 без checkout | TODO | Телефон, семья, предложения, календарь, заявка |
| N17 | QA/security/restore/rollback | TODO | Полный E2E и production rehearsal |
| N18 | Пилот сотрудников и тестовых семей | TODO | Вход и заявки без оплаты |
| N19 | Публичный релиз V1 | TODO | Только после gates |
| N20 | Приветственная выгода/бонусы V1.1 | CONDITIONAL P1 | Утвердить кассовое списание |
| N21 | Проверенные визиты/loyalty/push/reporting | P1 | Не делать fake LTV |
| N22 | Онлайн-платежи | LATER | Отдельное согласие владельца после независимого аудита |

**Из кода:**
- BoomBalaApp/backend/app/modules/mobile_auth/router.py: /request-otp и /verify-otp существуют, но production readiness SMS не подтверждён.
- BoomBalaApp/backend/README.md: deployed auth настроен на Clerk social и запрещает local OTP mock.
- BoomBalaApp/backend/app/api/router.py: уже есть mobile, admin, payments, loyalty, pass, customers; сначала аудит, затем изменения.
- BoomBalaApp/backend/app/db/models/: MobileUser, MobileChild, BirthdayRequest, Visit, IssuedTicket, MobilePayment.
- BoomBalaApp/codex/birthday-booking-v1: backend/alembic/versions/20261019_0050_birthday_booking_slots.py и app/modules/birthday_bookings/.
- boombala/platform/src/core/bookings.ts + migrations/006_bookings.sql: календарь, room/slot reservation и DB unique для защиты от double-booking.
- boombala/platform/src/core/attendance.ts + migrations/013_attendance.sql: отдельно регистрации QR, отдельно подтверждённые сотрудником входы.
- boombala/src/app/api/lead/route.ts и src/app/api/availability/route.ts: существующие формы и прокси; конфигурационные флаги требуют проверки.
- boombala/platform/migrations/004_crm.sql: contacts, lead_requests, consent_events, outbox.
- boombala/platform/src/app/(admin)/: действующие в коде разделы bookings, requests, contacts, attendance, users и др.; работоспособность живой среды не подтверждена.

---

## 5. ЭТАПЫ РЕАЛИЗАЦИИ ДО V1

### N01 — Backup и восстановление [BLOCKER; owner: VPS agent]
**Статус:** выполнено со слов владельца.  
**Осталось проверить:** snapshot; отдельный консистентный dump PostgreSQL; копия вне VPS; пробное восстановление в изолированную БД; RPO/RTO; порядок обратного переключения. Не публиковать секреты или персональные данные.  
**Acceptance:** test restore действительно прошёл, лог содержит дату и checksum, сайт не пострадал.

### N02 — SSH и ownership [BLOCKER; owner: VPS agent]
**Статус:** выполнено со слов владельца.  
**Проверки:** вход по ключу с passphrase; отдельный непривилегированный deploy user; sudo только где необходимо; ограничение SSH; emergency console; владельцу доступны DNS/домен/VPS/backup/GitHub.  
**Acceptance:** можно безопасно администрировать и восстановить доступ без друга/старого владельца репо.

### N03 — VPS 8 ГБ [P0; owner: VPS agent]
**Статус:** апгрейд подтверждён владельцем.  
**Проверки:** фактическая RAM, CPU, swap, свободный диск, site+CRM+DB, systemctl failed, HTTPS, реальные memory peaks. При необходимости алерт при нехватке диска. Не считать 8 ГБ гарантией, что две платформы и staging выдержат пики.  
**Acceptance:** измерения зафиксированы, сервисы работают.

### N04 — Read-only infrastructure + business audit [BLOCKER; owner: VPS agent; depends: N01-N03]
**Работа:**
1. Определить live deploy source, процесс-менеджер, nginx, порты, версии Node/Python/Postgres, systemd/Docker.
2. Снять безопасную инвентаризацию схем БД, объёмов, наличия персональных данных, доступов и бэкапов.
3. Проверить фактический сайт/CRM на VPS; не путать docs и production.
4. Проверить как заявки сейчас отправляются: Telegram-only, dual или strict, куда уходят ПДн.
5. Документировать роли staff, реально используемые экраны, что seed/mock.
6. Проверить 8 ГБ и границы staging (один VPS допускается при изоляции).
7. Зафиксировать риск TLS, firewall, monitoring, backup, платежных secrets.

**Артефакт:** docs/infrastructure/AS_IS_AUDIT.md (будущий артефакт, ещё не создан) с командами без секретов, архитектурой AS-IS, планом безопасных исправлений.
**Acceptance:** точно известно, какие production данные/процессы нельзя трогать.

### N05 — CI + PR hygiene [P0; owner: App agent; depends: none]
**Работа:**
- Проверить PR #1 (admin push API prefix), #2 (reactivation date tests), #3 (Flutter analyze). Не мержить неудачные PR.
- Сделать воспроизводимый pass backend migrations/tests, Vue build, Flutter analyze/tests и Android/iOS build в доступной среде.
- Установить реальные причины CI failures. GitHub Actions **уже запускается**; «нулевые runs» — устаревшая информация.
- Branch protection, least privilege токена, запрет deploy on unreviewed branch.
- Разобрать оставшиеся старые PR и bundle, не подтягивать старый StarKids автоматически.
- Release version tags + CHANGELOG. Не отключать тесты ради зелёного бейджа.

**Acceptance:** зелёный CI для интеграционной версии, главный SHA зафиксирован, build reproducible.  
**Не блокировать N04:** инфраструктурный аудит идёт параллельно.

### N06 — Staging [BLOCKER; owner: VPS agent + App agent; depends: N04]
**Работа:** FastAPI, тестовая PostgreSQL, отдельные роли/secrets/hostname, тестовые пользователи, изолированный доступ, TLS и мониторинг. Deploy через воспроизводимые systemd/контейнерные конфигурации; лимит ресурсов на одном VPS, независимо от production. Не использовать production Telegram/SMS/платежи и реальные PII.  
**Acceptance:** smoke tests, DB migrations, независимый rollback staging; production сайт не затронут.

### N07 — Target architecture + data ownership contract [BLOCKER; owners: оба агента; depends: N04]
**Предварительно:** FastAPI — кандидат в единый backend из-за семейных сущностей, билетов, visits и платежной истории, но выбор подтверждается сравнимыми трудозатратами. Сайт Next.js можно оставить отдельным frontend; монорепозиторий не является задачей.
**Артефакты:**
- docs/architecture/TARGET_ARCHITECTURE.md (будущий артефакт, ещё не создан; AS-IS и TO-BE).
- docs/architecture/ENTITY_OWNERSHIP.md (будущий артефакт, ещё не создан; один writer на сущность в каждой фазе).
- docs/architecture/API_CONTRACTS.md (будущий артефакт, ещё не создан; версии, auth, error semantics, idempotency).
- docs/architecture/MIGRATION_MAP.md (будущий артефакт, ещё не создан; old IDs → new IDs; KEEP/PORT/ADAPT/REMOVE).
- Принять решение, какую существующую Admin Panel сохранять; не писать третью.

**Acceptance:** утверждены единые источники данных для parent/child/contact, branch, package, room, slot, lead, booking, news, consent, visit; два агента не пишут конкурентные модули.

### N08 — Production phone OTP [BLOCKER; owner: App agent; depends: N06, N07]
**Решение владельца:** только номер телефона. Email/password и Google/Apple не являются основным входом V1.
**Работа:**
1. Выбрать реально доступный для номеров Казахстана SMS/OTP-провайдер, зафиксировать тариф, договор, sender ID и тестовое окружение. Либо доказать поддержку phone OTP текущим identity provider; не предполагать, что она есть.
2. Адаптировать auth с сохранением существующих mobile sessions и стабильного MobileUser identity.
3. Single-use challenges, короткий TTL, серверная генерация, хранение hash, попытки/ресенд/лимиты по IP и номеру, анти-enumeration, аудит без OTP в логах.
4. Нормализация +7, проверка владения номером, защита от дубликатов, понятная смена номера и учёт повторной выдачи SIM.
5. Защищённые session refresh/logout/revocation, device/session tests, удаление аккаунта.
6. Никаких OTP mock, fixed codes или debug bypass в staging/production.
7. Ручные E2E на физических iPhone и Android при реальном SMS.

**Acceptance:** регистрация/вход/повторный вход/неверный OTP/лимиты/смена номера работают на staging и в разрешённом production-пилоте; нет логов OTP и auth bypass.  
**Риск:** существующий backend/README.md сейчас ограничивает deployed bootstrap Clerk social; без N08 выпуск приложения с входом по номеру невозможен.

### N09 — Online payments OFF, not deleted [P0; owner: App agent; depends: N06]
**Работа:**
- Server-side feature gate на ВСЕ новые payment init/quote→checkout и платные pass purchase routes; запрет прямых API вызовов независимо от старой версии приложения.
- Скрыть checkout, Buy Ticket, paid pass CTA и ввод платежных данных в Flutter и admin.
- Проверить website: не рекламирует несуществующую онлайн-оплату.
- Не включать live provider secrets; проверить отказ в production конфигурации при попытке payment init.
- Не удалять MobilePayment, IssuedTicket, TicketRedemption, Visit, миграции или тесты.
- Если есть незавершённые реальные транзакции, сохранить безопасную callback/reconciliation обработку для обязательств, не включать новые.
- Тест: каждый public/mobile/admin платежный endpoint не может создать новый платёж; terminal/legacy данные читаются по правилам прав.

**Acceptance:** payment creation fail-closed E2E; владелец согласовал, что на V1 онлайн-оплаты нет.

### N10 — Common catalogue, pricing, news [P0; owners: оба агента; depends: N07]
**Работа:** ветка/филиал, часы и контакты, пакеты дней рождения, комнаты, ценовые правила (обычный/будни/дата), акции, новости, изображения, public caching, дата/часовой пояс Asia/Almaty. Сверить статические src/data на сайте с БД. Одна админка для публикации. Pricing snapshot при подтверждённой брони неизменяем.  
**Acceptance:** изменение опубликованной цены/пакета в одной системе появляется на сайте и в Flutter, без копирования JSON вручную.

### N11 — Unified lead intake, CRM pipeline [P0; owner: App agent + Web agent; depends: N07]
**Работа:** единая форма/модель заявки по сайт/Flutter/ручной ввод; подтверждённый телефон связывать с verified user, остальные web contacts не сливать автоматически; защита повторного submit/idempotency; status transitions; actor, branch scope, assignee, history, audit; надёжный Telegram outbox без пересылки лишних ПДн; реакция на недоступность сервиса.  
**Acceptance:** одна заявка с сайта → одна запись → одна очередь менеджера; повтор запроса не создаёт дубль; менеджер меняет статус и видит источник.

### N12 — Calendar availability + atomic birthday booking [P0; owners: App agent + Web agent; depends: N07, N10, N11]
**V1 parent experience:** календарь показывает действительно свободные даты/слоты и понятную цену; родитель отправляет **заявку**, а не получает гарантированную бронь. После подачи отображать «Ожидает подтверждения менеджера». Никаких депозитов и ложных гарантий.
**Operations:** менеджер подтверждает date+branch+room+slot; ручная бронь/блокировка/отмена, fixed price snapshot, history, audit.
**Existing implementations:** boombala/platform/src/core/bookings.ts + migration 006; BoomBalaApp/codex/birthday-booking-v1 + migration 0050. Сравнить инварианты и выбрать один источник записи. НЕЛЬЗЯ просто объединить таблицы/сервисы.
**Concurrency:** DB-level unique active reservation key должен включать branch при мультифилиальности (через branch+room identity или надёжный scoped room ID); одна активная бронь на ячейку и одну заявку; race tests 10+ writers; fail-closed availability при ошибке БД; не отдавать ПДн в публичном календаре.
**Acceptance:** две конкурентные брони одной ячейки дают ровно одну подтверждённую; сайт и приложение показывают занятость после подтверждения; неподтверждённая заявка слот не блокирует.

### N13 — Family, contacts, consent and privacy [BLOCKER для PII cutover; owners: оба агента; depends: N07, N08]
**Работа:** master profile + kids, separate anonymous contacts, provenance ID mapping, нормализация verified/unverified телефонов, история согласий с точной версией документов, правила отзыва/исправления, обработка запросов на удаление, разрешения на маркетинговые сообщения, локализация хранения данных и журналирование. Юрист владельца утверждает тексты и политику. Даты рождения детей собирать только при понятной цели, минимизировать доступ.  
**Acceptance:** нет ошибочного объединения двух родителей по неподтверждённому номеру, нет потери согласий; data migration dry run и сверка counts.

### N14 — One real admin panel [P0; owners: оба агента; depends: N07, N11, N12]
**Сначала выбор, затем миграция.** Сравнить Vue Admin BoomBalaApp и Next.js platform admin: стоимость отвязки от собственного DB, готовые RBAC/MFA/booking UX, поддержку staff, безопасность. Оставить ОДНУ.
**Минимальные модули V1:** owner dashboard (без fake revenue), unified lead inbox, birthday calendar, contacts/family с разрешениями, каталог, новости/акции, staff/RBAC, audit, consent/legal. Attendance допускается как отдельно обозначенный модуль, но не как оплаченные визиты.
**Security:** owner MFA, session revocation, branch scope, server-side permissions, VPN/zero-trust access при возможности, журнал критических действий. Payment admin скрыт.  
**Acceptance:** менеджер выполняет весь основной сценарий в одной админке; старая не может записывать те же сущности после cutover.

### N15 — Website migration [P0; owner: Web agent; depends: N10-N14]
**Работа:** public API для каталога, availability, leads, news; SEO/sitemap, mobile UX, отсутствие regressions; серверные секреты не попадают в браузер; PII только по проверенному маршруту, csrf/rate-limit; отказоустойчивые состояния; feature flags и rollback old route. Для каждой сущности cutover read-only → shadow compare без дублей → single writer, а не dual writes.
**Acceptance:** сайт не потерял SEO/маршруты/формы, заявки идут в общую CRM, старый writer выключен, online payment нигде не обещается.

### N16 — Flutter V1 UX [P0; owner: App agent; depends: N08-N12]
**Навигация:** Главная / Праздники / Акции / Профиль. Филиалы — маршруты из Home/пакетов.
**Flow:** phone OTP → имя → возможность добавить ребёнка → home; не заставлять длинную анкету до ценности. Пакеты и календарь свободных дат/слотов, заявка, статус/связь с менеджером. Актуальные мероприятия, филиалы, тарифы, семейный профиль, согласия/документы, удаление аккаунта.
**Главная:** события/предложения, актуальный birthday context, активные заявки; ни платёжных карточек, ни пустых tabs «Бонусы».
**Качество:** реальные API, loading/empty/error, pagination where needed, отсутствие placeholders, screen reader basics, RU/KK по согласованному объёму, реальная iOS/Android сборка, crash monitoring, release configs.
**Acceptance:** пользователь проходит все основные сценарии без контакта с checkout.

### N17 — Full-system E2E + security + restore [BLOCKER; owners: оба агента; depends: N08-N16]
**Тестовые сценарии:**
- Телефонный OTP: правильный/неправильный/истёкший/повтор/рейты.
- Семья: профиль, ребёнок, два родителя с совпадающим незаверенным номером в старых заявках.
- Публичный календарь: одинаковая availability на сайте и телефоне, таймаут DB не показывает фальшивую свободу.
- Заявка: один submission → одна CRM-запись, Telegram failure → outbox retry.
- 2 менеджера → один слот; ручная бронь/блок/отмена; immutable quote.
- Акции и новости: draft/published/unpublished по всем клиентам.
- Consent QR: документ нужной версии; регистрация без подтверждения персонала НЕ равна attendance.
- Payment init и обходы UI: denied.
- RBAC/CSRF/CORS/session/logout/MFA, file upload, экспорт ПДн, secrets, SQL injection protection.
- Миграция данных: counts, orphan FKs, duplicate mappings, timezone Asia/Almaty.
- Рестарт БД/бэкенда, restore drill, rollback staging, финальная копия.
- Физические устройства и магазины приложений; App Store/Play policy checklist.

**Acceptance:** все BLOCKER закрыты, нет SEV-1/SEV-2, протокол испытаний привязан к SHA и конфигурации.

### N18 — Staff pilot and training [P0; owner: Product owner + Web agent; depends: N17]
**Работа:** 1–2 менеджера + админ тестируют реальный процесс на синтетических/пилотных данных: заявка, звонок, ручная бронь, просмотр календаря, обновление цены, редактирование новости. Создать короткие инструкции и канал для ошибок. Отдельно проверить согласия, QR-плакат, операционный процесс на входе. Массовый маркетинг пока OFF.
**Acceptance:** менеджер выполняет рабочие задачи без второй CRM и без разработчика рядом.

### N19 — Production V1 cutover [P0; owner: Product owner + VPS agent; depends: N17-N18]
**Порядок:** fresh backup + checksum → release SHA → migration dry-run/approval → ограничение записей старой системы → перенос с сохранением IDs/history → сверка counts → переключение site/API → синтетический smoke test → наблюдение → расширение охвата. План возврата учитывать совместимость схемы и новые записи: одного DNS rollback недостаточно. Старые БД не удалять до окончания периода наблюдения.
**Acceptance:** сайт работает, Flutter авторизуется по телефону, единая заявка и бронирование доказаны, ни одного успешного online payment init, staff работает в одной системе, мониторинг и emergency playbook готовы.
**Готовность к маркетингу:** только после App Store/Google Play approval, юридических документов, SMS, push consent и поддержки.

---

## 6. QR / ATTENDANCE — ЧТО НЕ ПУТАТЬ

| Сущность | Значение | Участие в V1 |
|---|---|---|
| Consent QR / QR плакат | Открывает юридическую форму: правила + согласия | YES |
| ConsentRegistration | Факт подачи формы взрослым; имя, optional phone, детей сколько заявлено | YES, если legal и hosting approved |
| AttendanceEntry | Подтверждение сотрудником реально вошедших детей; не равно оплате | Использовать существующее аккуратно, если есть staff workflow |
| IssuedTicket QR | Право входа по подтверждённому билету из платежного контура | OFF для новых онлайн-покупок |
| Family/loyalty QR | Идентификатор семьи/операции скидки | НЕ нужен для V1, добавлять только при доказанной операции |

**Решение:** не строить новый Family QR ради красоты. В V1 сохранить сайт /consent и его подтверждения; использовать точные термины «зарегистрировано», «ожидается», «сотрудник подтвердил вход». Никогда автоматически не записывать Visit/BONUS за открытие QR формы.

---

## 7. БОНУСЫ БЕЗ ПЛАТЕЖКИ — ОПЕРАЦИОННЫЙ ПЛАН

### 7.1 Что технически возможно

Онлайн-платёж **не нужен** для маркетингового поощрения: центр может выдать скидку/купон на кассе. Но без связи с POS/iiko нельзя достоверно начислять процент от каждой покупки автоматически, и нельзя гарантировать синхронность списания скидки с внешней кассовой операцией.

### 7.2 Рекомендуемый V1.1: одноразовая приветственная выгода

1. Родитель завершает **реальную phone OTP** регистрацию.
2. Backend создаёт **одно право на welcome reward** (по политике один раз на verified family/phone; учитывать риск повторных аккаунтов, смены телефона).
3. Приложение показывает условия и статус «Доступно», не вводит в заблуждение валютным эквивалентом до утверждения правил.
4. Родитель на кассе просит использовать скидку/вознаграждение.
5. Сотрудник в ограниченном admin workflow открывает entitlement по подтверждённому идентификатору или одноразовому коду.
6. Сотрудник вводит уникальный номер чека/операции POS, сумму/филиал в пределах условий и подтверждает факт применения скидки в кассе.
7. Backend атомарно закрывает право, запрещает второе погашение, пишет staff ID, время, кассу, причину; ежедневная сверка с POS.

**Если касса не может оформить скидку или не умеет возвращать уникальный номер чека, выпуск денежной welcome-награды откладывается.** Можно начать с прозрачного неденежного промопредложения, которое центр реально способен обслужить.

**Acceptance:** повтор с тем же кодом/запросом не даёт вторую скидку; при сбое POS сотрудник имеет процедуру отмены/корректировки с аудиторским следом; reconciliation возможна.

### 7.3 Полноценный loyalty ledger — после V1

- Учитывать начисление, списание, expiry и отмены в неизменяемом журнале.
- Unique business event + idempotency для каждой записи.
- Не начислять процент за покупку по неподтверждённому чеку, ручной текстовой сумме клиента или только по consent QR.
- Управление лимитами и бюджетом owner, anti-fraud на admin, аудит.
- POS/iiko/Каспи/кассовые данные — интеграция только после подтверждённого доступного API и полномочий.
- Тариф: 1 бонус = ? ₸, какой cap списания, срок действия, категории товаров, можно ли вместе с акциями — владелец утверждает письменно.
- Отображать денежный баланс в приложении только тогда, когда правила и операционный контур действительно готовы.

---

## 8. ДВА АГЕНТА — RACI И ГРАНИЦЫ

| Направление | Ведущий | Reviewer |
|---|---|---|
| N04, VPS, nginx, backups, staging deployment | Web/VPS agent | App agent |
| N05, N08, N09, Flutter, FastAPI | App agent | Web/VPS agent |
| Entity mapping, booking model, cutover | Оба, с одним назначенным владельцем PR | Владелец проекта |
| Existing site CMS/calendar migration | Web/VPS agent | App agent |
| Единая админка | Назначить после N07 | Другой агент |
| E2E, security, production go/no-go | Совместно | Владелец проекта |

**Правила:** оба агента могут читать оба репозитория. Одна задача — один owner. Никто не делает production migrations, меняет DNS или secrets без согласования и backup. Миграционные файлы append-only, не переписывать применённые. Ни один агент не должен одновременно писать в один бизнес-объект через два backend.

**Стандарт ответа агента:** ANALYZED_SHA, FILES/ENDPOINTS/MIGRATIONS, DONE/PARTIAL/MOCK/MISSING, changes, tests with commands and results, risks, rollback, next PR. Никаких фейковых DONE.

---

## 9. ПРЕДЛАГАЕМЫЙ PR BACKLOG

Каждый PR должен быть относительно небольшим и проверяемым; номера PR ниже — плановые, не реальные GitHub номера.

| Batch | Назначение | Зависимость |
|---|---|---|
| PR-A | CI fixes: исправить существующие failing checks, pin toolchains | N05 |
| PR-B | Документированные payment gates + negative endpoint tests | N06, N09 |
| PR-C | Phone OTP design + provider adapter + production tests | N06, N08 |
| PR-D | Entity ownership + API contracts + migration mapping | N07 |
| PR-E | Каталог филиалов/праздников + public read API | N07, N10 |
| PR-F | Unified lead intake/idempotency/outbox | N10, N11 |
| PR-G | Atomic birthday booking port + PostgreSQL race tests | N11, N12 |
| PR-H | Public availability and booking form to unified API | N12 |
| PR-I | CRM staff experience + RBAC + single admin selection | N12, N14 |
| PR-J | Consent/contacts mapping + retention and privacy lifecycle | N13 |
| PR-K | Flutter phone onboarding + family + birthday calendar/lead UI | N08, N11-N12 |
| PR-L | Content/promotions integration site+mobile | N10, N15-N16 |
| PR-M | Full-system E2E / deployment/rollback manifests | N17-N19 |
| PR-N | Welcome benefit/redeem/reconciliation, only if approved | N20 |

**Нельзя:** PR с копированием всего boombala/platform в backend без модели миграции; «поправить CI» путём удаления job; автоматический merge старого bundle без race tests; production миграции без backup.

---

## 10. RELEASE GATES — ЧЕКЛИСТ ДЛЯ ВЫПУСКА V1

- [ ] Фактический VPS audit и проверенный backup/restore.
- [ ] Один выбранный backend и data ownership.
- [ ] Staging изолирован от production.
- [ ] CI проходит, production builds подписаны и конфиги корректны.
- [ ] Phone OTP через реального провайдера, ни одного mock пути.
- [ ] Auth/session/logout/children безопасны.
- [ ] Payment init во всех ветках запрещён server-side.
- [ ] Каталог/тарифы/пакеты совпадают у сайта, Flutter и CRM.
- [ ] Публичный календарь корректен и не показывает «свободно» при недоступной БД.
- [ ] Заявка сайт/Flutter → одна запись и workflow менеджера.
- [ ] 2 менеджера не создают двойную бронь; цена snapshot фиксирована.
- [ ] Одна админка + роли/MFA/audit.
- [ ] Согласия/документы утверждены, нет смешения QR согласия с Visit.
- [ ] Миграция выполнена на staging и сверена; реальные данные не потеряны.
- [ ] Обновлены privacy policy, пользовательские условия, поддержка и удаление аккаунта.
- [ ] Работающий мониторинг ошибок/бэкапов/диска и playbook отката.
- [ ] Пилот менеджеров и реальных устройств пройден.
- [ ] Владелец одобрил релиз **без онлайн-оплаты**.

**Welcome reward — отдельный gate и отдельный feature flag. Его неготовность не держит V1, не обещать его в рекламе до запуска.**

---

## 11. ПЛАН ПОСЛЕ V1

| Этап | Приоритет | Условие начала |
|---|---|---|
| N20: Welcome reward / cashier redemption | P1 | Утверждённые правила и кассовое списание/сверка |
| N21a: Подтверждённые визиты и корректная связка с family | P1 | Staff check-in, idempotency, privacy |
| N21b: Loyalty ledger, rules and manual/auto accrual | P1 | Достоверные бизнес-события и антифрод |
| N21c: Push кампании, birthday reminders | P1 | Реальные согласия, device tokens, доставка |
| N21d: Маленький owner dashboard | P1 | Источники данных, нет fake revenue |
| P2: membership, POS/iiko интеграция, referrals | P2 | Владелец доказал спрос и доступные API |
| N22: Online payments | LATER | Независимый security audit, refund/reversal, webhook/idempotency, owner approval |

**К возврату платежей:** payment provider contract, refunds, settlement/reconciliation, double-issuance and redemption, QR replay, incident response, пилот на малой аудитории. Владелец отдельно подтверждает риск и разрешение на включение.

---

## 12. ПЛАН БЛИЖАЙШИХ ДЕЙСТВИЙ (NEXT 10 WORK PACKETS)

1. **N03 verify:** сохранить факт RAM=8GB, nginx/site/DB up, загрузка; ничего не менять.
2. **N04 VPS agent:** read-only аудит production, доступов, backups, data volumes, реально используемой CRM.
3. **N05 App agent:** закончить зелёный CI и разобрать открытые PR. Без молчаливого merge.
4. **N07 оба агента:** короткий совместный architecture review с матрицей entity ownership и сравнением Vue/Next admin.
5. **N06 VPS agent:** подготовить staging с синтетической БД и выключенными реальными integration.
6. **N08 App agent:** выбрать phone OTP provider, доказать поддержку +7 и успешный production-like E2E.
7. **N09 App agent:** server-side payment off в отдельном PR и негативные тесты.
8. **N10-N11 оба:** общий каталог и intake, затем заявки из сайта/Flutter.
9. **N12 оба:** выбрать booking kernel и провести PostgreSQL concurrency acceptance.
10. **N13-N16 оба:** единая админка, семейные данные, сайт и мобильные экраны.

Зависимые этапы не начинать до нужных интерфейсов; независимые N04 и N05 можно выполнять параллельно.

---

## 13. РИСКИ И НЕОПРЕДЕЛЁННОСТИ

| Риск | Контроль |
|---|---|
| Нет рабочего SMS OTP для Казахстана | BLOCKER N08; договор/provider E2E до Flutter-release |
| Две системы пишут одну бронь | Single writer и DB uniqueness; N07/N12 |
| Контакты разных людей ошибочно объединяются | Verified vs unverified phone, provenance, manual resolution |
| Нет настоящей кассовой сверки бонусов | Не включать денежные бонусы до регламента кассы |
| QR consent ошибочно считается визитом | Раздельные сущности и KPI, staff confirmation |
| Сломан действующий сайт после cutover | Flags, old read-only, smoke tests, fallback |
| Неправильная production локализация данных | Инвентаризация размещения и юрист оператора |
| Отсутствует реальный backup restore | Test restore before changes |
| Мало RAM/CPU при параллельных сервисах | Снимать реальные метрики, ограничивать staging, rollback |
| Не пройдены магазины приложений | Release checklists + реальные устройства |
| Попытка «побыстрее» включить оплату | Server gate + explicit owner sign-off |

---

## 14. ОТКРЫТЫЕ РЕШЕНИЯ И КТО ИХ ПРИНИМАЕТ

| Решение | Ответственный | Когда нужно |
|---|---|---|
| Какой провайдер реальных SMS/OTP и бюджет | Tech Lead + владелец | До N08 реализации |
| Один основной backend / одна админка | Tech Lead после N04/N07 | До N10-N14 |
| Какие реальные данные уже есть в VPS PostgreSQL | VPS agent | N04 |
| Точные слоты, длительности и цена пакетов по филиалам | Операционный менеджер | До N12 пилота |
| Кто подтверждает брони и в какие сроки | Владелец + менеджер | До N18 |
| Юридические документы и срок хранения ПДн | Владелец + юрист | До N13/N19 |
| Приветственная выгода: сумма, условия, лимит, касса | Владелец + касса + Tech Lead | До N20, НЕ блокирует V1 |
| Поддержка RU/KK в релизе | Владелец | До N16 приёмки |
| Официальный go-live и маркетинговая кампания | Владелец | После N17/N18 |

---

## 15. ОЦЕНКА И СПОСОБ ПЕРЕПЛАНИРОВАНИЯ

**Диапазон до V1:** ориентировочно 8–18 календарных недель для одного основного разработчика с AI-агентами, при наличии доступного VPS, SMS-провайдера, юридических решений и без переписывания UI с нуля. Это не дата обязательства; после N04/N07 уточнить по модульным оценкам.

Не расходовать недели на механическое объединение Git-репозиториев, смену UI-стека ради эстетики и надстройку бонусов над недостоверными визитами.

**Главный принцип:** V1 лучше с четырьмя надёжными сценариями и работающей CRM, чем с двадцатью непроверенными вкладками.

---

## 16. ЖУРНАЛ РЕШЕНИЙ И ОБНОВЛЕНИЙ

| Дата | Решение | Причина |
|---|---|---|
| 2026-10-25 | StarKids/develop перенесён в собственный BoomBalaApp/main | GitHub ownership, сохранение истории |
| 2026-10-26 | Владелец временно запретил online payments | Недостаточное доверие к платёжной безопасности |
| 2026-10-26 | Login по телефону; реальный OTP — BLOCKER | Пользовательский выбор и выявленный backend gap |
| 2026-10-26 | Публичный календарь праздников — обязательный V1 | Явное продуктовое решение |
| 2026-10-26 | QR согласия сохраняется, не равен платёжному QR | Существующая система сайта |
| 2026-10-26 | Бонусы — только с кассовой операцией/аудитом, отдельно от V1 gate | Нет online payment/POS синхронизации |
| 2026-10-26 | VPS 8 ГБ, CRM сотрудниками ещё не используется | Подтверждено владельцем |

**При каждом изменении ROADMAP:** обновить номер версии, дату, конкретные SHA и причины смены приоритета. Не отмечать DONE на основании названия файла или успешной сборки без соответствующего E2E.

**NEXT ACTION:** N04 — read-only инвентаризация фактической production-инфраструктуры агентом сайта; N05 — параллельное исправление CI агентом приложения. Прежде чем писать единый backend, объединить результаты этих двух работ в N07.

---

## 17. Фактическое обновление после unified-platform review (2026-10-28)

Это обновление не заменяет исходные milestone-условия и не объявляет staging или
production готовыми без фактического доказательства.

- `BoomBalaApp` `origin/main`: `4b2ebdb26ba2c25d5dad15ebef7f6350a4a5f51b`.
- `boombala` `origin/main`: `a615e0e4473fb16f16c192736a72cd81bbbb9d04`.
- Backend payment creation server-gated OFF; historical callbacks and payment
  records preserved.
- New birthday confirmation requires a positive `manager_manual` payment fact;
  PostgreSQL occupancy/idempotency/race proofs remain required release evidence.
- Next.js CRM is the retained admin interface. The FastAPI CRM adapter is
  fail-closed and remains OFF until per-staff auth/branch delegation is proven.
- Website unified lead adapter is OFF by default. No dual-write fallback is
  permitted after an explicit unified path is selected.
- N08, N10, N13, N17, N18 and N19 remain BLOCKED by external credentials,
  catalog/data/legal reconciliation, VPS access and staging E2E evidence.
- Production VPS, DNS, live database, secrets and writer cutover were not changed.

See `docs/INTEGRATION_RELEASE_AUDIT_2026-10-28.md` for the evidence matrix,
security findings, test results and cutover gates.

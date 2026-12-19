# Unified FastAPI API V1

**Статус:** контракт для согласования и последующей реализации. Этот документ не означает, что
production уже переведён на FastAPI.

**Источник:** `BoomBalaApp` `origin/main` (`9b65ae5` на момент подготовки), сайт PR #32
`shodymq/boombala` и проверенные инварианты `platform/src/core/bookings.ts` +
`platform/migrations/006_bookings.sql`.

## 1. Границы V1

FastAPI является целевым единым backend для сайта и Flutter. Next.js остаётся публичным
frontend/BFF и основной CRM-панелью сотрудников до отдельного решения N14. Vue Admin не
получает второго writer для тех же заявок или броней.

В V1:

- нет новых онлайн-платежей;
- один `MobileUser` является родительской identity для сайта и Flutter;
- заявка и подтверждённая бронь — разные состояния;
- публичная доступность не содержит персональных данных;
- анонимный контакт не связывается с аккаунтом только по введённому телефону.

Все идентификаторы ниже являются серверными значениями. Если значение ещё не найдено в
каталоге/БД, клиент не имеет права подставлять slug или «временный» UUID.

## 2. Версия и маршруты

Все маршруты имеют префикс `/api/v1`.

### Уже существующие маршруты (совместимость)

Эти маршруты найдены в текущем FastAPI-коде и не считаются доказательством production phone
OTP:

| Метод | Путь | Назначение |
|---|---|---|
| `POST` | `/mobile/auth/request-otp` | Запрос challenge; mock разрешён только development/test |
| `POST` | `/mobile/auth/verify-otp` | Проверка challenge и выдача mobile session |
| `POST` | `/mobile/auth/refresh` | Ротация access/refresh |
| `POST` | `/mobile/auth/logout` | Отзыв access session |
| `GET` | `/mobile/auth/current-user` или `/mobile/auth/me` | Текущий `MobileUser` |
| `GET/POST/PATCH/DELETE` | `/mobile/me/children...` | Дети владельца аккаунта |
| `POST` | `/mobile/leads/contact` | Contact lead |
| `POST` | `/mobile/leads/birthday` | Birthday lead |
| `GET` | `/mobile/leads/birthday` и `/{id}` | Заявки authenticated parent |

Существующий `BirthdayLeadCreate` не покрывает форму сайта: в нём отсутствуют room, slot,
consent и UTM, а `branchId` обязателен. До появления адаптера production-site не переключается
на этот route.

### V1-контракт

| Метод | Путь | Доступ | Назначение |
|---|---|---|---|
| `GET` | `/public/availability` | public read-only | Свободные комнаты/слоты и определённая цена |
| `POST` | `/public/leads/birthday` | только site BFF service auth | Заявка из публичного сайта |
| `POST` | `/mobile/leads/birthday` | Bearer `MobileUser` или явно разрешённый anonymous flow | Та же canonical lead сущность из Flutter |
| `GET` | `/mobile/leads/birthday` | Bearer `MobileUser` | Заявки родителя, только его данные |
| `GET` | `/mobile/leads/birthday/{leadId}` | Bearer `MobileUser` | Одна заявка родителя |

`/public/leads/birthday` не принимает bearer из браузера. Next.js BFF валидирует форму,
антиспам и consent, затем делает server-to-server запрос. Точный cutover включается только
после shadow-сравнения и отдельного решения N15.

## 3. Identity и сессии

### Canonical identity

`MobileUser.id` — единственный стабильный идентификатор родителя. Он используется в Flutter,
в site BFF session и в связях с `MobileChild`, leads и consent history. Отдельный постоянный
`WebUser` для того же человека не создаётся.

Сайт и Flutter имеют разные transport sessions, но после успешной проверки OTP обе сессии
разрешаются к одному `MobileUser.id`:

- Flutter: Bearer access token + rotating refresh token;
- сайт: server-side BFF session, cookie `HttpOnly; Secure; SameSite=Lax` с opaque token;
- access/refresh токены FastAPI не возвращаются в браузер и не кладутся в localStorage;
- logout отзывает BFF session и FastAPI refresh/session chain;
- смена/добавление ребёнка работает по `MobileUser.id`, поэтому другое устройство не создаёт
  новую семью.

Существующие стабильные `MobileUser` и `MobileChild` IDs сохраняются при миграции. Слияние
старых anonymous contacts выполняется только через доказанное владение телефоном и отдельное
аудируемое решение, не по совпадению строки телефона.

### Phone OTP

Текущие тела совместимости:

```json
POST /api/v1/mobile/auth/request-otp
{"phone":"+77001234567"}
```

```json
POST /api/v1/mobile/auth/verify-otp
{"phone":"+77001234567","code":"123456","verification_id":"..."}
```

Production contract требует нормализацию Казахстана к E.164, одноразовый challenge, hash кода
в БД, TTL, лимит попыток, resend cooldown, лимиты по IP+телефону+device и одинаковое
неразглашающее сообщение для неизвестного номера. OTP не пишется в логи, ответы и tracing.

`OTP_MOCK_MODE`/`otp_mock_mode` разрешён только в development/test. Для staging/production
он должен быть false, а SMS provider credentials и E2E доставки обязательны. Реальный
провайдер Казахстана в этом PR не объявляется подключённым: provider, договор, sender ID,
credentials и тестовый номер — BLOCKER N08.

## 4. Сайт → FastAPI

Сайт отправляет запросы только из Next.js server runtime. Browser не видит service secret.

Для website lead реализован следующий обязательный механизм:

```text
X-Service-Id: <non-secret service id>
X-Request-Id: <uuid>
X-Request-Timestamp: <unix seconds>
X-Request-Nonce: <unique nonce>
X-Request-Signature: hex(HMAC-SHA256(secret,
  method + "\n" + path + "\n" + timestamp + "\n" + nonce + "\n" + sha256(body)))
```

FastAPI проверяет allowlist service id, timestamp window, nonce replay, signature и body hash.
Секрет хранится только в server env, ротируется с overlap и не попадает в client bundle.
Простого заголовка, который можно воспроизвести из браузера, недостаточно.

`POST /public/leads/birthday` реализован, но по умолчанию fail-closed: нужны
`WEBSITE_LEAD_SERVICE_SECRETS` (JSON object: service id → массив текущего и предыдущего
server-only HMAC secrets, каждый минимум 32 символа) и `REDIS_URL`. Пустая allowlist,
некорректные ключи выбранного сервиса или недоступный Redis дают `503 not_configured`.
Секреты сайта независимы от CRM credentials. Rotation: временно настроить оба ключа,
переключить BFF, затем удалить старый после окончания окна и in-flight запросов.

`WEBSITE_LEAD_TIMESTAMP_WINDOW_SECONDS` по умолчанию 300 (1–900): принимается timestamp
в пределах ±window секунд серверного времени. Nonce — 8–128 ASCII символов `[A-Za-z0-9_-]`,
signature — 64 lowercase hex символа. Подписываются uppercase method, полный URL path
(`/api/v1/public/leads/birthday`, без query), точная строка timestamp/nonce и lowercase
hex SHA256 **исходных байтов body**, без JSON reserialization. Все configured keys
проверяются через constant-time comparison. После успешной подписи Redis атомарно
выполняет `SET NX EX` для hash(service id + nonce), TTL = `2 * window + 1` секунд;
nonce общий для всех workers, повтор даёт `401 authentication_required`, как и остальные
ошибки credentials. При validation error nonce тоже использован: retry требует нового
nonce, timestamp и подписи. In-memory fallback отсутствует. Redis должен сохранять
nonce на весь TTL без eviction; потеря/очистка Redis-state требует выдержать полное
окно до возобновления traffic. Проверка staging и включение сайта остаются отдельными
условиями cutover. Публичный availability допускает unauthenticated read-only вызов только с
rate-limit, cache/no-store policy и fail-closed обработкой БД; сайт всё равно вызывает его
через BFF, чтобы не раскрывать topology.

Антиспам для site BFF: same-origin/CSRF check для cookie flow, нормализованный IP, rate limit
по IP и по нормализованному телефону, honeypot, ограничение тела, `Idempotency-Key`, короткий
timeout, запрет PII в логах. Это дополняет, а не заменяет server authentication.

## 5. Общие IDs и каталог

| Сущность | Canonical API поле | Правило |
|---|---|---|
| Филиал | `branchId` | Обязателен для lead/availability; default branch не выдумывается |
| Пакет | `packageId` | Серверный ID каталога; текущие site values вроде `wow-party` требуют явной mapping table |
| Комната | `roomId` | Серверный ID комнаты, scoped к филиалу; label не является ID |
| Слот | `slotId` | ID из каталога слотов; legacy numeric/code значения мапятся таблицей, не hardcode в клиенте |
| Цена | `priceKzt`, `priceSource` | Только если для выбранных branch/package/date правила определены |

Текущая boombala booking schema имеет `bb.rooms`, `bb.time_slots`, `bb.packages`, но не
выражает multi-branch ownership каталога. Ветка FastAPI `birthday-booking-v1` имеет `branch_id`,
но hardcodes room `1..4` и slot codes и не содержит price snapshot. Это несовместимые
представления, а не готовый общий каталог.

**BLOCKER CATALOG-001:** получить реальный mapping branch/package/room/slot из production
каталога и утвердить branch-scoped schema. До этого API возвращает `not_configured`/`unavailable`,
а не придуманную свободу или цену.

## 6. Поля формы сайта → canonical lead

Каноническая команда заявки должна поддерживать:

```json
{
  "branchId": "<catalog id>",
  "packageId": "<catalog id>",
  "roomId": "<catalog id or null>",
  "slotId": "<catalog id or null>",
  "requestedDate": "YYYY-MM-DD",
  "children": 2,
  "name": "Parent name",
  "phone": "+10000000000",
  "consent": [{"documentId":"<uuid>","version":3,"event":"given"}],
  "page": "/birthday",
  "referrer": "https://example.invalid/",
  "utm": {"source":"...","medium":"...","campaign":"..."}
}
```

`roomId` и `slotId` — предпочтение заявки и не занимают ячейку. Только confirmed booking
создаёт reservation. `children` — число детей, не guestCount; если бизнесу нужны оба значения,
они имеют разные поля.

FastAPI сохраняет эти предпочтения в `birthday_requests.preferred_room_id` и
`birthday_requests.preferred_slot_id` без FK до утверждения branch-scoped catalog mapping.
Это позволяет не терять legacy значения сайта, но не делает их валидными для бронирования:
подтверждение проверяет отдельные canonical `roomId`/`slotId` каталога, а pending lead
никогда не создаёт occupancy.

Текущая форма `src/app/api/lead/route.ts` отправляет `date`, `package`, `room`, `slot`,
`children`, `consent`, page/referrer/UTM и idempotency. Адаптер обязан сохранить provenance и
не помещать эти поля в свободный `comment`.

### Реализованный минимальный website lead adapter

Endpoint использует существующий `LeadService` и ту же `birthday_requests`/CRM inbox,
возвращает `201 {requestId, submittedAt, nextStep}`; не создаёт бронь или family identity.
Пока принимается **существующий backend формат**, а не будущая команда выше:

```json
{
  "branchId": "<existing active branch id>",
  "packageId": null,
  "preferredDate": "2099-05-15",
  "roomId": null,
  "slotId": null,
  "guestCount": null,
  "name": "Parent name",
  "phone": "+10000000000",
  "consent": true,
  "consentDocumentKind": "personal_data_consent",
  "consentDocumentVersion": 3,
  "consentMethod": "web_checkbox",
  "sourcePage": "/birthday",
  "sourceReferrer": null,
  "utmSource": null,
  "utmMedium": null,
  "utmCampaign": null
}
```

Это пример transport shape с placeholders, не production catalog или legal mapping.
`consent` обязан быть JSON boolean `true`; kind, positive version и `web_checkbox`
обязательны и сохраняются с серверным consent time. Endpoint сам устанавливает
`source=website`, даже если body содержит другой допустимый legacy source. Неизвестные
поля отклоняются; family/campaign/conversation IDs и body `idempotencyKey` допускают
только null. `comment` остаётся необязательным сообщением, provenance хранится отдельно.
`Idempotency-Key` header обязателен (8–128 ASCII символов `[A-Za-z0-9_-]`),
сервер хеширует его со scope service id + operation/endpoint. Повтор с новым HMAC nonce
и тем же валидированным body возвращает исходный `201` response. Порядок JSON ключей,
отсутствующие optional поля против null и legacy `source` не меняют fingerprint.
SHA256 fingerprint канонического input хранится атомарно с заявкой в
`birthday_requests.website_input_fingerprint` (migration `20261031_0062`). Другой input
с тем же scoped key даёт `409 idempotency_conflict`, включая unique-constraint race
recovery; существующая запись без fingerprint также fail-closed даёт `409`.
Ни ключи, ни body, ни credentials не логируются. Все fixtures синтетические.
`guestCount` и consent version принимают только JSON integer (не bool/string/float),
дата — строку `YYYY-MM-DD`, обязательные текстовые значения не могут быть blank,
телефон должен содержать 10–15 цифр в дополнение к legacy phone pattern.

`CONSENT-001` остаётся blocker: проверяется наличие consent metadata, но соответствие
kind/version published legal document не доказано; `documentId`/append-only events
будущей команды ещё не поддержаны этим adapter. `children` не подменяется `guestCount`:
сейчас отклоняется, пока не согласовано отдельное поле хранения числа детей. BFF обязан
явно адаптировать текущий формат и не отправлять будущую команду как уже реализованную.
Никакие catalog mappings, legal versions или production credentials не создаются.

Локальная проверка (SQLite in-memory, Redis mocked; без внешних данных):

```sh
APP_ENV=test DATABASE_URL=sqlite:// JWT_SECRET_KEY=local-test-key-local-test-key-local-test-key PYTHONPATH=backend python -m unittest backend/app/tests/test_public_birthday_lead.py backend/app/tests/test_birthday_lead_endpoint.py backend/app/tests/test_birthday_lead_v2.py
```

Ошибки используют `{error: {code, message, details}}`: `401 authentication_required`,
`503 not_configured`, `422 validation_error`, `409 idempotency_conflict`.
Проверки branch/package используют существующие ошибки LeadService. Response и logs
не содержат body, phone/name или credentials; `X-Request-ID` возвращается middleware.


## 7. Availability и booking invariants

### Public availability — frozen FastAPI shape

```text
GET /api/v1/public/availability?branchId=<id>&date=2026-11-01
GET /api/v1/public/availability?branchId=<id>&month=2026-11
```

Ровно один из `date` или `month` обязателен. Публичное имя query-параметра — **`branchId`**;
`branch_id` не является частью V1. `roomId`, `slotId` и `packageId` можно передавать повторно.
Все slot IDs в FastAPI — строки из каталога. Это не означает, что старый сайт обязан менять
свои числовые IDs: преобразование выполняется в Next.js adapter.

День и месяц используют одну нормализованную структуру FastAPI. В месячном ответе `date` не
заполняется, а каждый cell содержит собственную дату:

```json
{
  "branchId": "<catalog branch id>",
  "date": "2026-11-01",
  "month": null,
  "rooms": [{"id":"<room id>","name":"Room A"}],
  "slots": [{"id":"<slot id>","code":"morning","startsAt":"10:00","endsAt":"14:00"}],
  "availability": [
    {"date":"2026-11-01","roomId":"<room id>","slotId":"<slot id>","status":"free"},
    {"date":"2026-11-01","roomId":"<room id>","slotId":"<other slot id>","status":"busy"}
  ],
  "packages": [
    {"id":"<package id>","name":"Party","priceKzt":null,"priceSource":null},
    {"id":"<other package id>","name":"Premium","priceKzt":null,"priceSource":null}
  ]
}
```

```json
{
  "branchId": "<catalog branch id>",
  "date": null,
  "month": "2026-11",
  "rooms": [{"id":"<room id>","name":"Room A"}],
  "slots": [{"id":"<slot id>","code":"morning","startsAt":"10:00","endsAt":"14:00"}],
  "availability": [
    {"date":"2026-11-01","roomId":"<room id>","slotId":"<slot id>","status":"free"},
    {"date":"2026-11-02","roomId":"<room id>","slotId":"<slot id>","status":"busy"}
  ],
  "packages": []
}
```

`status` бывает только `free` или `busy` в успешном ответе. Недоступность — не cell status:
ошибка БД, unknown catalog, incomplete mapping или timeout возвращают HTTP 503:

```json
{
  "error": {
    "code": "availability_unavailable",
    "message": "Availability is temporarily unavailable.",
    "details": []
  }
}
```

Каждый ответ, включая ошибку, возвращает `X-Request-ID`. Цена отсутствует как
`priceKzt: null, priceSource: null`; такая цена не должна отображаться как ноль.

Next.js adapter PR #34 преобразует этот ответ в legacy `AvailabilityPanel` shape:

- `branchId` → внутренний configured branch value;
- `availability[]` группируется по `slotId`, а `free` cells становятся `freeRoomIds`;
- `packages[]` превращается в legacy `prices` map, `priceSource` (`base|weekday|date`) сохраняется;
- месяц группируется в `days[date][slotId] = число free rooms` и `roomCount`;
- строковый FastAPI `slotId` преобразуется в legacy numeric ID только через явную mapping table;
- adapter не генерирует free data и не принимает `customer`, `phone`, `note` или reservation IDs.

FastAPI не будет одновременно поддерживать `branch_id`, `freeRoomIds`, `prices` map или
числовой slot ID как альтернативные публичные контракты.

`priceSource` в публичном FastAPI V1 имеет ровно значения `date`, `weekday`, `base` или
`null`. `catalog_base` не является API-значением: если legacy fixture или внутренний
каталог использует это имя, адаптер обязан нормализовать его в `base` до ответа клиенту.
FastAPI не принимает `catalog_base` и не публикует его.

`priceKzt` в примерах намеренно `null`: реальные суммы не фиксируются документацией. При
наличии утверждённого правила FastAPI возвращает положительный integer из каталога и его
`priceSource` (`date`, `weekday` или `base`). При отсутствии правила клиент показывает пакет
как недоступный для покупки, а не как бесплатный.

### Canonical reservation model

Логическая модель — перенос проверенных инвариантов `bb.slot_reservations` в branch-scoped
FastAPI schema, а не параллельное сохранение `birthday_bookings` и `birthday_slot_blocks`.
Целевой migration contract использует следующие физические сущности в общей PostgreSQL БД:

- `birthday_booking_rooms`: `id`, `branch_id`, name, active flag;
- `birthday_booking_slots`: `id`, time bounds, active flag;
- `birthday_slot_reservations`: booking/block, branch/date/room/slot, request/contact/package,
  immutable price snapshot, release/audit fields;
- existing `branches`, `birthday_packages`, `birthday_requests` остаются владельцами своих
  identities и не дублируются в reservation tables.

Никаких rows каталога или branch mappings не добавляется этой контрактной документацией.
Миграция должна сначала сверить реальные `bb.rooms`, `bb.time_slots`, `bb.packages` и
FastAPI IDs, затем заполнить mapping в отдельном approved migration plan.

Инварианты canonical reservation:

- `lead_request` не занимает слот;
- `reservation.kind` — `booking` или `block`; оба вида занимают одну и ту же ячейку;
- активная уникальность: `(branch_id, booking_date, room_id, slot_id)` where `released_at IS NULL`;
- один active reservation на заявку;
- confirmation и price snapshot в одной транзакции;
- цена фиксируется при подтверждении и не меняется от последующих правил;
- отмена/release сохраняет строку истории, не делает delete;
- PostgreSQL unique violation — нормальный `409 slot_taken`, включая race 10+ writers;
- pending lead не влияет на public availability;
- booking writer один: CRM/admin service до успешного cutover, затем FastAPI.

Ветка `codex/birthday-booking-v1` полезна как evidence для locking/branch checks, но её
отдельные tables не становятся вторым источником: hardcoded room/slot, отсутствие price
snapshot, delete при cancel и раздельные unique constraints для booking/block требуют адаптации.

### Canonical admin booking mutations

До утверждённого `CATALOG-001` и отдельного согласования cutover эти routes не включаются для
production traffic. `BIRTHDAY_BOOKING_ENABLED` по умолчанию `false`; staging/production при
выключенном флаге возвращают `503 booking_not_enabled`. Они являются
единственным FastAPI writer-контрактом для новой реализации; существующий Next.js writer
остаётся владельцем до отдельного cutover. Одновременная запись из двух систем запрещена.

```text
POST /api/v1/admin/birthday-bookings/confirm
POST /api/v1/admin/birthday-slots/block
POST /api/v1/admin/birthday-reservations/{reservationId}/release
```

Авторизация — существующая CRM admin session/Bearer, разрешённая через
`get_admin_lead_access`; browser не вызывает эти routes напрямую. В CRM допускаются
только `super_admin` (owner) и `sales_manager` (banquet manager); `operator` запрещён.

Подтверждение принимает заявку, выбранные catalog IDs и обязательный ключ повтора:

```json
{
  "requestId": "<birthday request id>",
  "bookingDate": "YYYY-MM-DD",
  "roomId": "<branch-scoped room id>",
  "slotId": "<catalog slot id>",
  "packageId": "<branch-scoped package id>",
  "agreedPriceKzt": "<positive integer supplied by an authorized manager>",
  "idempotencyKey": "<opaque key, 8-128 chars>",
  "note": null
}
```

`agreedPriceKzt` обязателен для confirmation и принимается только от роли, уже имеющей право
подтверждения (`sales_manager`, `super_admin`). Это согласованная итоговая сумма,
а не автоматически вычисленное значение из каталога. `BirthdayPackage.price_from` — только
публичная цена «от» и никогда не подставляется в reservation как выручка.

Успешный ответ фиксирует согласованную цену на момент confirmation. Значения, начинающиеся с
`<...>`, являются placeholders и не должны попадать в запрос:

```json
{
  "id": "<reservation id>",
  "kind": "booking",
  "status": "confirmed",
  "requestId": "<birthday request id>",
  "branchId": "<branch id>",
  "bookingDate": "YYYY-MM-DD",
  "roomId": "<room id>",
  "slotId": "<slot id>",
  "packageId": "<package id>",
  "priceKzt": "<positive manager-agreed integer>",
  "priceSource": "manager_agreed",
  "note": null,
  "releasedAt": null
}
```

В этом contract example строка `<positive manager-agreed integer>` — placeholder, не реальная
цена. Production response содержит положительный integer, переданный authorized manager.
Отсутствующее, нулевое или отрицательное значение отклоняется как `422 validation_error`;
reservation не создаётся. Отсутствие package/catalog mapping даёт `409 package_not_configured`.
Согласованная сумма также записывается в `birthday_requests.agreed_amount_tenge` и
`expected_amount_tenge`; исходный `package_price_snapshot` не переписывается.

Блокировка принимает `branchId`, дату, room/slot, reason и idempotency key; ответ имеет
`kind: "block"`, `status: "blocked"`, `packageId: null`, `priceKzt: null` и
`priceSource: null`. Release возвращает ту же reservation с `status: "released"`, сохраняет
строку и audit trail, освобождая active occupancy. Pending lead никогда не создаёт
reservation и не блокирует слот.

Правила confirmation:

- `birthday_slot_reservations` — единственная occupancy authority для booking и block;
- PostgreSQL unique partial constraint на `(branch_id, booking_date, room_id, slot_id)` с
  `released_at IS NULL` возвращает `409 slot_taken`, включая конкурентные попытки;
- confirmation, request status `booked`, immutable manager-agreed price snapshot, idempotency result и audit
  row фиксируются одной транзакцией;
- release не удаляет строку; она записывает `released_at`, actor и reason;
- idempotency scope: `(adminUserId, operation, idempotencyKey)` плюс request fingerprint;
  одинаковый fingerprint повторяет ответ, другой fingerprint возвращает
  `409 idempotency_conflict`;
- ошибки booking: `birthday_request_not_found` (404), `branch_access_denied` (403),
  `room_not_configured`/`slot_not_configured`/`package_not_configured` (409),
  `request_already_booked`/`reservation_already_released` (409),
  `booking_date_in_past` (422), `slot_taken` (409), `booking_not_enabled` (503).

## 8. Errors и correlation

Каждый ответ принимает `X-Request-ID` (UUID или ограниченный безопасный формат), генерирует его
при отсутствии, возвращает тот же `X-Request-ID` и пишет только correlation/route/status/latency.
`X-Correlation-ID` принимается как compatibility alias, но наружу возвращается canonical
`X-Request-ID`.

Основной формат:

```json
{
  "error": {
    "code": "availability_unavailable",
    "message": "Availability is temporarily unavailable.",
    "details": []
  }
}
```

Коды V1: `validation_error` (422), `authentication_required` (401),
`authorization_required` (403), `rate_limited` (429), `slot_taken` (409),
`idempotency_conflict` (409), `package_not_configured` (409), `request_already_booked` (409),
`reservation_already_released` (409), `not_configured` (503), `availability_unavailable` (503),
`internal_server_error` (500). Сообщения не содержат phone, token, SQL, URL secret или PII.

Текущий birthday route имеет legacy validation shape `{message, errors}`. Он сохраняется для
совместимости до versioned cutover; новые public endpoints используют основной `error` shape.

## 9. Idempotency

Для `POST` заявки и будущей confirmation-команды обязателен `Idempotency-Key` (UUID/opaque,
8–128 chars). Ключ scoped к `actor + operation + endpoint` и хранится вместе с canonical
request fingerprint и результатом:

- повтор с тем же ключом и тем же fingerprint возвращает первоначальный результат;
- тот же ключ с другим body даёт `409 idempotency_conflict`;
- запись ключа и заявки выполняется в одной транзакции;
- timeout после commit безопасно повторить;
- отсутствие ключа не заменяется случайным значением на backend для write contract.

Платёжные idempotency/history tables не удаляются и не используются для новых продаж.

## 10. PII и consent history

Источники истины:

- `MobileUser`/`MobileChild` — verified family profile;
- anonymous `Contact`/lead — отдельная запись с `source` и `phone_verification=unverified`;
- `lead_request` — бизнес-заявка и attribution, не identity merge;
- `legal_documents` + append-only `consent_events` — точная версия документа и событие given/revoked;
- QR consent registration не является ticket, payment или Visit.

Каждое согласие ссылается на immutable `documentId` и `version`, хранит method/source/time и
связь с lead/registration. `consent: true` без document version нельзя считать юридическим
доказательством. Маркетинговое согласие и обязательное согласие на обработку данных — разные
events.

Автоматическое присоединение anonymous contact к `MobileUser` разрешено только после успешного
OTP challenge для того же нормализованного телефона и явного правила ownership; совпадение
телефона в старой заявке само по себе недостаточно.

## 11. Blockers перед включением сайта

1. `SITE-AUTH-001`: HMAC/nonce replay реализованы; остаются staging verification, rotation и server-only env provisioning.
2. `CATALOG-001`: утвердить реальные branch/package/room/slot IDs и branch-scoped catalog.
3. `BOOKING-001`: принять migration из `bb.slot_reservations` в FastAPI schema; не мержить
   hardcoded `birthday-booking-v1` как параллельный writer.
4. `CONSENT-001`: сопоставить checkbox сайта с published legal document version.
5. `CORR-001`: добавить FastAPI middleware для request ID и единый error envelope.
6. `OTP-001`: реальный Kazakhstan SMS provider, credentials и E2E; до этого OTP production OFF.
7. `SITE-CUTOVER-001`: shadow compare, outbox/retry и доказательство одной записи без dual writer.
8. `SITE-IDEMPOTENCY-001`: fingerprint и `409` реализованы локально; migration и staging verification остаются условиями cutover.
9. `SITE-CHILDREN-001`: отдельное согласованное поле children, без подмены guestCount.

## 12. Acceptance для Claude Code

Claude Code должен использовать этот файл как source of truth. Нельзя добавлять endpoint,
ID mapping, mock OTP, default branch или fixture catalog, которых здесь нет. Для любой
неизвестной записи остановиться на `not_configured`/`unavailable` и открыть blocker.


## Implemented manual birthday refund facts

FastAPI implements `POST /api/v1/admin/birthday-requests/{id}/manual-refunds` for
an already-completed manual refund. The authenticated staff actor, immutable fact,
audit record, validation, idempotency, and CRM detail fields are documented in
[CRM_FASTAPI_BRIDGE_V1.md](CRM_FASTAPI_BRIDGE_V1.md#recording-completed-manual-birthday-refunds).
This command does not move money or change lead/reservation status. Cumulative
refunds cannot exceed persisted `manager_manual` payment facts. Confirmation's
10,000 KZT requirement is a single, non-refunded initial-deposit fact; additional
receipts cannot replace it. Booking timeline `paidKzt` is the remaining amount of
that initial deposit after refunds allocated to it. Migration `20261102_0065`
preserves historical payment kinds and refund allocations as unknown. An
unclassified manual payment or unallocated refund marks payment status
`unreconciled` and reports `paidKzt` as zero pending manual review.
Future payment receipt and refund timestamps are rejected.
This documents local
implementation, not a production deployment or CRM frontend rollout.

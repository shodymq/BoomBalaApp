# Production catalog: what must exist before release

The app shows only what the API returns. In release builds there is no seed fallback and no invented price: if a branch has no data the app shows "prices are not published for this branch" or the "could not load prices, ask at the box office" message with a retry button, and the visit-rules block is hidden (`ticket_prices_sheet.dart`, `api_prices_rules_repository.dart`, covered by `api_prices_rules_repository_test.dart`). A 404 on `GET /branches/{id}/prices-rules` therefore cannot crash the app or show wrong prices, but it does mean an empty screen for the parent. The owner must approve and load the data below (admin panel or CRM, not by editing the database by hand).

| Data | Endpoint the app reads | Owner approves |
|---|---|---|
| Active branches: name, city, address, working hours, phone, WhatsApp, photo | `GET /branches` | ____ |
| Ticket and pass prices per branch (read-only, no online purchase) | `GET /branches/{id}/tickets` | ____ |
| Visit rules per branch (age, socks, accompanying adult, safety) | `GET /branches/{id}/prices-rules` | ____ |
| Birthday packages per branch with price and capacity | birthday packages API | ____ |
| Rooms and time slots if shown to the parent | birthday slots API | ____ |

Release rule: every active branch must have all rows approved and a reviewer must open the app on a release build against the production API (read-only) and compare each screen with the approved sheet. Kazakh texts need native review before they are loaded. `0 ₸` must not be published as a price.

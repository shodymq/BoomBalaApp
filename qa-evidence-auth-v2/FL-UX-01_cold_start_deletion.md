# FL-UX-01 — account deletion for a phone+password user after cold start

Backend: 0a1bc296 stand (dev harness forces deleteWithPassword capability, see RUNTIME_CHECK). Client: iOS simulator iPhone 17 Pro, debug build with MOBILE_PHONE_PASSWORD_V2_ENABLED=true. Fictional number +7 701 000 92 07; password/key not recorded.

Before the fix (found by Antigravity, source-level): after a restart the V2 switches stay at the fail-closed default, so Profile -> Delete offered only Google/Apple.

After the fix, real taps: register -> account key screen confirmed -> onboarding -> Home -> `xcrun simctl terminate` + relaunch (session restored, Home) -> Profile -> "Удалить аккаунт" -> page shows "Подтвердить паролем" (not Google/Apple) -> tick understanding -> password sheet -> "Аккаунт удалён" -> app back on the sign-in screen -> POST /auth/phone/password/login with the same credentials: 401 invalid_credentials (neutral).

Regression tests: test/features/security/security_widgets_test.dart group "deletion after cold start (FL-UX-01)" (config read pending -> spinner, no provider buttons; config read fails -> retry, no provider buttons).

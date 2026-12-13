# FL-UX-01 real Flutter E2E on backend e58838dc (BE-14) — no capability overrides

Date: 2026-12-13. Local disposable stack only (PG17 :55444, Redis :56391, backend 127.0.0.1:8795). Synthetic phone +77010009301.
Backend: BoomBalaApp bundle chain b63041dd -> c3c23db -> 9707d85 -> e58838dc (tree 37902d8fecec09380d6385905c54fadb3e2f62e9, matches Antigravity's acceptance).
Harness (be14_server.py): installs ONLY the in-process ProfileABinding (APP_ENV=test), exactly as backend/scripts/auth_v2_capabilities_rehearsal.py does.
`assert not app.dependency_overrides` before and after; NO response rewriting / middleware / config route replacement (the old e2e0a1 harness did all three).
App: auth-v2-flutter @ PR #62 head, debug iOS simulator build, MOBILE_PHONE_PASSWORD_V2_ENABLED=true, API http://127.0.0.1:8795.

| Step | Result | Evidence |
|---|---|---|
| /auth/phone/config (unmodified) | phoneV2 register/login/resume/passwordReauth true | curl |
| register + account key + onboarding | home reached | - |
| Profile > Security shows "Сменить пароль" and "Удалить аккаунт" | capabilities changePassword/deleteWithPassword true from the REAL backend | 01-security-real-capabilities.png |
| change password (reauth with current password) | "Пароль изменён"; session replaced and still valid | 02-password-changed.png |
| cold start (terminate + relaunch) | authenticated home restored, no re-login | 03-cold-start-after-change.png |
| delete account after cold start (deletion page loads PhoneV2Config itself) | password option offered; confirmed with the NEW password; "Аккаунт удалён" | 04-account-deleted.png |
| login after deletion, new and old password | HTTP 401 invalid_credentials both | curl |
| DB | mobile_users tombstone: phone empty, is_active=false; both sessions revoked | psql |
| deletion journal | 1 line, no phone/password material | grep |

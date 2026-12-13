# Android physical-device acceptance: Auth V2 (FL-P1-03)

Status: **checklist only. No physical Android device has been used so far.** The
emulator matrix (see `RUNTIME_CHECK.md`, "Round 6") is not a Keystore proof on
real hardware: emulator Keystore is software-backed, storage is fast and
unlike a phone's flash/vendor TEE. This file is what a person with a real phone
runs before Auth V2 can be called accepted on Android.

Scope: fictional numbers only (`+7 701 000 XX XX`), a **local disposable**
backend, no real OTP/SMS, no production URL, production flags OFF.

## 0. What you need

- A physical Android phone (USB debugging on). Ideally two different vendors/
  OS versions (for example a Pixel on a stock build and a Samsung/Xiaomi, since
  OEM Keystore/TEE and aggressive process-killing differ). Note model, Android
  version, and whether the lock screen is set (Keystore behaves differently
  with/without a secure lock screen).
- `adb` (Android platform-tools), a Mac/Linux host on the **same Wi-Fi** as the
  phone, and the disposable backend from the rehearsal runbook listening on a
  LAN-reachable address (bind `0.0.0.0` only for the test, firewall to the LAN).
  Alternative without Wi-Fi: `adb reverse tcp:8793 tcp:8793` and build the app
  against `http://127.0.0.1:8793/api/v1/mobile`.
- The debug APK built below (it carries the debug-only storage diagnostics).

## 1. Build and install

```bash
cd mobile_app
flutter build apk --debug \
  --dart-define=MOBILE_APP_ENV=development \
  --dart-define=MOBILE_API_BASE_URL=http://127.0.0.1:8793/api/v1/mobile \
  --dart-define=MOBILE_PHONE_PASSWORD_V2_ENABLED=true \
  --dart-define=SECURE_STORAGE_DIAG=true
shasum -a 256 build/app/outputs/flutter-apk/app-debug.apk
adb reverse tcp:8793 tcp:8793
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

`SECURE_STORAGE_DIAG=true` only has effect in a debug build
(`lib/debug/secure_storage_diagnostics.dart`). It logs the operation, the
storage key *name* (user id masked), the outcome and duration. **Never a value.**
A release/profile build does not contain it.

## 2. One attempt (repeat the whole block per row of the table below)

1. Fresh state: `adb uninstall kz.boombala.app`, then `adb install -r ...`, then
   `adb shell pm clear kz.boombala.app`. (Every attempt starts from a fresh
   install; Keystore entries are deleted with the app.)
2. `adb logcat -c`, start the app, **Войти по номеру и паролю** -> phone ->
   **Создать аккаунт** -> password -> consent -> **Создать аккаунт**.
3. The moment the screen **«Сохраните ключ аккаунта»** appears, start a timer.
   Do **not** tap "Я сохранил(а)".
4. Kill the process at the time in the table:
   `adb shell am force-stop kz.boombala.app` (a "swipe away from recents" is
   also worth doing for a few attempts: OEMs kill differently; record which).
   For a harder variant also try `adb shell kill -9 $(adb shell pidof kz.boombala.app)`
   and a hard power-off of the phone (long-press power) at the "+2 s" row.
5. **Before** relaunch, record what is on disk (debug build only):
   ```bash
   adb shell run-as kz.boombala.app cat shared_prefs/FlutterSecureStorage.xml \
     | sed -E 's/>[^<]{30,}</>[VALUE]</g'
   ```
   Note whether three entries exist: `…mobile_auth_session_v2`,
   `…recovery_handle_v1_<id>`, `…recovery_handle_unconfirmed_v1_<id>`.
   Never paste the values.
6. Relaunch. Record where the app lands:
   - onboarding / home (**session kept**), or
   - the login gateway «Войти по номеру и паролю» (**session LOST**).
7. If the session is kept, open Profile -> the notice «Вы не подтвердили
   сохранение ключа» / Security Center banner **must** be present and
   «Показать ключ» must show the same key once more (the key is not screenshotted:
   the screen is `FLAG_SECURE`).
8. Save `adb logcat -d | grep -E "SSDIAG|FlutterSecureStorage|Keystore|Deleting all|\[AUTH\]"`.
9. **Cold-start read time** (the cause found on the emulator): in the log find
   `SSDIAG ... op=read key=mobile_auth_session_v2 outcome=present(...) took=<N>ms`
   for the first read after the relaunch and note `<N>`. Also note any
   `[AUTH] bootstrap failed: TimeoutException`. The fixed build waits up to 25 s
   for this read; on the emulator it took 2.7-3.4 s. If a phone shows `<N>` above
   ~10 s, record it: that is a device-specific Keystore problem, not a pass.

## 3. Table to fill (minimum 5 attempts per row, per device)

| Moment of kill after the key screen appears | Attempts | Session kept | Key copy on disk | Unconfirmed flag on disk | Notes |
|---|---|---|---|---|---|
| immediately (as fast as you can) | 5 | | | | |
| +2 s | 5 | | | | |
| +3 s | 5 | | | | |
| +6 s | 5 | | | | |
| +12 s | 5 | | | | |
| power-off at +2 s (hard) | 3 | | | | |

**Pass:** every attempt keeps the session, the key copy and the unconfirmed flag,
and the Profile notice is shown. **Any single loss is a failure** of FL-P1-03:
attach the `SSDIAG` log of that attempt and the Android/vendor/lock-screen details.

## 4. Other things to check on the same phone

- `FLAG_SECURE`: on the key screen `adb exec-out screencap -p > k.png` gives a
  black image; the system "Recents" thumbnail of the app on that screen is hidden.
- Screenshots on every other screen work normally.
- Android "Back" on the key screen does not skip the key (the confirm button is
  the only exit) and does not lose the session.
- Rotate the phone, switch to another app for 30 s and back on the key screen:
  the key is still the same, the session survives.
- Low-memory kill: open several heavy apps with the key screen in the
  background, return: same expectations as the kill rows above.
- Backup: `allowBackup=false` in the manifest. After `adb backup`-style restore
  there must be no session (check the manifest value in the APK you test).
- Airplane mode right after registration and a kill: the session survives and
  the app does not log the user out because of the missing network.

## 5. What to hand back

The filled table, the device list (model, Android version, lock screen yes/no),
the `SSDIAG` log excerpts of any failed attempt (no values), and the APK SHA-256.
Do not paste screenshots of the key.

## Emulator result (not a physical device)
Fixed build (25 s read / 28 s restore), backend 0a1bc296: 20/20 attempts kept the session after kill at +0/+2.5/+6/+12 s (first read 0.9-4.1 s, 0 timeouts). Before the fix on 112e440: 5/8 lost with data intact on disk. Emulator Keystore is not proof: run the table above on a real phone.

## 6. Added 2026-12-13: release-build and platform checks on the same phone

Run after section 3 (the Keystore matrix needs the debug build; these need the release build).

1. Build the release APK with a throwaway key (never the real upload key) using the dart-defines in `docs/release/RELEASE_BUILD_RUN.md`, then
   `python3 -I scripts/release/check_android_platform.py <apk>` must print `RESULT: PASS` (targetSdk 36, versionCode, 16 KB aligned 64-bit libraries). Script lives on PR shodymq/BoomBalaApp#73.
2. On the phone: `adb shell getconf PAGE_SIZE` (4096 or 16384). If an Android 15+ device offers developer option "Boot with 16 KB page size", boot it once and repeat sections 2-3 for the "+2 s" row: the app must start and keep the session.
3. Release build only: no `SSDIAG` lines in logcat, `adb shell dumpsys package kz.boombala.app | grep -E "versionCode|targetSdk|flags"` shows no `DEBUGGABLE`, and `run-as` is refused.
4. Google sign-in (needs the owner's Google OAuth Android client with the SHA-1 of the signing key in use): record success or the exact error code. Not testable with a throwaway key; owner gate.
5. Record result per device in `docs/release/DEVICE_QA_MATRIX.md`.

## 7. Added 2026-12-14: dedicated test device only, and never touch existing installs

Run this protocol **only on a phone that is handed over for testing**. It is not run on anyone's own phone.

Pre-flight on the phone, before any install (write the output into the evidence folder):

```bash
adb devices -l                                   # exactly one device, the dedicated one
adb shell pm list packages | grep -i -E "boombala|bala"   # is kz.boombala.app already there?
adb shell dumpsys package kz.boombala.app | grep -E "versionName|versionCode|flags=|signatures|firstInstallTime|lastUpdateTime"
adb shell pm list users                          # note secondary users / work profile
```

Rules:
1. If `kz.boombala.app` is **not** installed: proceed with section 1.
2. If it **is** installed: stop. Do not run `adb uninstall`, `pm clear`, `pm uninstall`, `adb install -r -d`, or a "clear data" from Settings. A debug APK signed with a different key would require an uninstall, which erases that app's data. Ask the device owner whether it is a test install they are happy to lose, and write the answer down. A same-signature `adb install -r` upgrade is the only update path that is allowed without asking.
3. Never log in with a personal number, personal Google account or a real child's data. Fictional numbers and the disposable backend only (see the scope at the top).
4. Do not enable or test push, payments, OTP/SMS or the child module in this run: they are OFF in the candidate and not part of FL-P1-03.
5. When done, leave the phone as found: remove the test build only if the owner of the phone says so, and say in the evidence what was left installed.

Result sheet to hand back (no secrets): device model, Android version, patch level, lock-screen type, page size, `adb shell getprop ro.product.manufacturer`, pre-flight output, the section 3 table, section 6 results, the build SHA-256 and the candidate commit.

FL-P1-03 stays **open** until that sheet exists for at least one physical phone.

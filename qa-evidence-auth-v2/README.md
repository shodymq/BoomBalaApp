# Auth V2 Flutter — visual smoke evidence

Widget-test renders (NOT a device/emulator run) of the Auth V2 screens with a
**fake backend** (`test/helpers/fake_phone_password.dart`). No server, no real OTP.
Regenerate:

    cd mobile_app && flutter test test/screenshots/auth_v2_shots_test.dart \
      --dart-define=MOBILE_PHONE_PASSWORD_V2_ENABLED=true \
      --dart-define=SHOT_DIR=<abs path to this dir> --dart-define=SHOT_TAG=v2

Files: `v2_<screen>_<locale>-<theme>-<width>[-x<textScale>].png`; screens:
01 phone, 02 gateway, 03 sign-in (error), 04 create, 05 resume, 06 account key.
Variants: ru-light-390, ru-dark-390, kk-light-390, kk-dark-320-x1.5, ru-light-320.
The viewport is cropped to the screen height; taller content scrolls.
Kazakh strings are drafts pending native review.
07 = gateway in a no-OTP build (no recovery/otpTransports): "Не помню пароль" is
still shown; its honest dialog text is asserted in widget tests (the dialog is
an overlay, outside the screenshot boundary).

## Security Center family (v2_10..v2_15)
Regenerate: `flutter test test/screenshots/security_shots_test.dart --dart-define=MOBILE_PHONE_PASSWORD_V2_ENABLED=true --dart-define=SHOT_DIR=<this dir> --dart-define=SHOT_TAG=v2`
10 Security Center (devices, sign-in methods with link/unlink, password, key, codes), 11 devices load error,
12 password change, 13 reauth sheet with wrong password, 14 verification with OTP unavailable
(`capability_unavailable`), 15 deletion with the password branch. Same 5 variants as above
(ru/kk, light/dark, 390/320, x1.5). Fake repositories only; NOT an emulator run. Runtime not verified.

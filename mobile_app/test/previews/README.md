# Local auth preview

The preview uses the real Flutter auth screens and controller with the
in-memory repositories in `local_auth_fixture.dart`. It does not initialize
the production app or an API client.

From `mobile_app/`:

```sh
flutter run --no-pub -d web-server \
  --web-hostname 127.0.0.1 --web-port 8765 \
  -t test/previews/local_auth_preview.dart
```

Open <http://127.0.0.1:8765> and choose **Войти по телефону**. The fictional
phone `+7 700 000 00 00` is prefilled. Submit `not the fixture password` to
see the error, then `violet comet fern 2048` to sign in. The next screen is
the existing onboarding page; it has not been ported from Figma.

Run the automated check and regenerate its 390×844 screenshots:

```sh
flutter test --no-pub test/previews/local_auth_demo_test.dart
```

The test writes `wrong-password.png` and
`successful-login-next-screen.png` to `../evidence/local-auth-preview/`.
It blocks HTTP and asserts that no request was attempted. These images are
Flutter test renders, not iOS Simulator captures.

The iPhone 17 Pro Simulator build remains blocked by Pods with deployment
targets 9.0–13.0: Xcode 26.4 supports simulator targets starting at iOS 15.
The web preview does not require changing Pods or lockfiles.

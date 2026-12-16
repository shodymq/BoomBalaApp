# Local auth preview

The preview uses the real Flutter auth screens and controller with the
in-memory repositories in `local_auth_fixture.dart`. It does not initialize
the production app or an API client.

From `mobile_app/`:

```sh
flutter run --no-pub -d web-server \
  --no-web-resources-cdn \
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

## Visual review

Create password: [Figma 24:181](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=24-181),
implemented in `c3b74b0`. The [comparison](../../../evidence/figma-createpass/comparison-createpass.png)
uses the same 390×844 viewport and removes the system status and home areas.
The [Figma frame](../../../evidence/figma-createpass/figma-ru-frame-390x844.png),
[Flutter render](../../../evidence/figma-createpass/flutter-create-empty.png)
and [difference](../../../evidence/figma-createpass/diff-createpass.png) are
also available. The app keeps one password field, the configured minimum of
12 characters and mandatory consent; Figma shows two fields and an 8-character
hint. The account key remains the next step in the existing flow.

The [wrong-password render](../../../evidence/local-auth-preview/wrong-password.png)
and [post-login render](../../../evidence/local-auth-preview/successful-login-next-screen.png)
come from the local Flutter test. The post-login onboarding page still uses
the existing design.

Figma's [recovery frame](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=24-197)
links to `24:131`. The existing recovery flow also requires independent proof
and a new password, so that prototype branch has not replaced it. The
[success frame](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=24-210)
links to `107:74`; the app still follows its account-key and onboarding gates.

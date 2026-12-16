# Local auth preview

The preview uses the real Flutter auth screens and controller with the
in-memory repositories in `local_auth_fixture.dart`. It does not initialize
the production app or an API client.

For a browser preview with external requests blocked, run from `mobile_app/`:

```sh
flutter build web --no-pub --no-web-resources-cdn \
  -t test/previews/local_auth_preview.dart
python3 test/previews/serve_local_auth_preview.py
```

Open <http://127.0.0.1:8766>. The local server adds a Content Security Policy
that permits resources from the preview origin and blocks external services.
Rebuild after changing the preview or app code.

For Flutter's development server, the existing command remains available:

```sh
flutter run --no-pub -d web-server \
  --no-web-resources-cdn \
  --web-hostname 127.0.0.1 --web-port 8765 \
  -t test/previews/local_auth_preview.dart
```

Open <http://127.0.0.1:8765> and choose **Войти по телефону**. The development
server does not add the preview's Content Security Policy. The fictional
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

The [onboarding route review](../../../evidence/onboarding-route-review/README.md)
explains why the Figma first-run frame has not been applied to this page.

Figma's [recovery frame](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=24-197)
links to `24:131`. The existing recovery flow also requires independent proof
and a new password, so that prototype branch has not replaced it. The
[success frame](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=24-210)
links to `107:74`; the app still follows its account-key and onboarding gates.

## Local branch preview

From `mobile_app/`, build and serve the offline branch preview with

```sh
python3 test/previews/build_branch_preview.py
python3 test/previews/serve_local_auth_preview.py --directory build/branch-preview --port 8767
```

Open <http://127.0.0.1:8767> and select **Филиал**. On macOS, the isolated
WebKit smoke test captures the home and branch screens and checks for blocked
external font requests. With the server running, use

```sh
swift test/previews/branch_webkit_smoke.swift http://127.0.0.1:8767/ /tmp
```

The build registers the Flutter SDK's local Roboto for CanvasKit and keeps
fallback requests on the preview origin. The server blocks external resources
and disables caching for local rebuilds. Flutter's Google sign-in plugin may
attempt to load its script at startup. The preview's CSP blocks it.
The WebKit captures are in [branch-safari](../../../evidence/branch-safari/).

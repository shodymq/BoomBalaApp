# Bundled fonts (google_fonts asset lookup)

`google_fonts` resolves `google_fonts/<Family>-<Weight>.ttf` from the asset
bundle before touching the network, so the app renders Nunito and Onest offline.

- Nunito (ExtraBold, Black) and Onest (Regular, SemiBold): SIL Open Font
  License 1.1, https://fonts.google.com/ . Same families as boombala.kz.
- Only weights the design system requests are bundled (see `SKTextStyles`).
  Add a file here before using a new weight, otherwise the app tries the network.

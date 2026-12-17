# figma_gen

Turns Figma frames into Flutter pages that match the frame 1:1 (every layer at
its Figma coordinates, RU/KK strings, light/dark colours, images, SVG icons,
shadows, gradients). Used for screens that have no hand-written Flutter yet.

Pipeline
1. A Figma dump (`use_figma`) writes compact rows per layer, the Kazakh strings
   and the dark-theme colour differences → `dumps/<slug>.json`
   (`mk.py` + `build_*.py` build dumps for repeating patterns).
2. Images come from Figma `download_assets` into `assets/images/gen/<hash12>.<ext>`.
3. `python3 tool/figma_gen/gen_all.py` regenerates
   `lib/features/figma_gen/screens/*.dart` and `index.dart` from `screens.txt`.
4. `links_raw.json` holds the Figma prototype links; `screens/links.dart` is the
   table the demo uses to wire taps (`taps['<layer name>#<n>']`).

Runtime helpers: `lib/core/figma/figma_gen.dart`. Tests: `test/gen`.
Generated pages draw fixture text from the dump; real data should be passed in
through `slots` (replace a layer named `Input / …` or `Slot / …`) and `taps`.

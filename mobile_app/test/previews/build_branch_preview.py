import argparse
import json
from pathlib import Path
import shutil
import subprocess


root = Path(__file__).resolve().parents[2]
flutter = shutil.which("flutter")
if not flutter:
    raise SystemExit("Flutter must be on PATH.")

parser = argparse.ArgumentParser()
parser.add_argument("--target", default="test/previews/local_branch_preview.dart")
parser.add_argument("--output", default="build/branch-preview")
args = parser.parse_args()
output = root / args.output
subprocess.run(
    [
        flutter, "build", "web", "--no-pub", "--no-web-resources-cdn",
        f"--output={output}", "-t", args.target,
    ],
    cwd=root,
    check=True,
)

# CanvasKit otherwise fetches its default Roboto from Google Fonts.
sdk = Path(flutter).resolve().parents[1]
fonts = sdk / "bin" / "cache" / "artifacts" / "material_fonts"
local_fonts = output / "assets" / "preview_fonts"
local_fonts.mkdir(parents=True, exist_ok=True)
shutil.copy2(fonts / "Roboto-Regular.ttf", local_fonts)
shutil.copy2(fonts / "Roboto_LICENSE.txt", local_fonts)
manifest_path = output / "assets" / "FontManifest.json"
manifest = json.loads(manifest_path.read_text())
if any(font["family"] == "Roboto" for font in manifest):
    raise SystemExit("Roboto is already registered. Review the preview build.")
manifest.append({"family": "Roboto", "fonts": [{"asset": "preview_fonts/Roboto-Regular.ttf"}]})
manifest_path.write_text(json.dumps(manifest))

bootstrap = output / "flutter_bootstrap.js"
source = bootstrap.read_text()
initialize = "engineInitializer.initializeEngine()"
if source.count(initialize) != 1:
    raise SystemExit("Flutter bootstrap changed. Review the preview configuration.")
source = source.replace(
    initialize,
    'engineInitializer.initializeEngine({fontFallbackBaseUrl: "/preview-fonts/"})',
)

# WebKit can suspend animation frames in a hidden preview window.
source = """
(() => {
  const requestFrame = window.requestAnimationFrame.bind(window);
  const cancelFrame = window.cancelAnimationFrame.bind(window);
  const timers = new Map();
  let nextId = 0;
  window.requestAnimationFrame = callback => {
    if (!document.hidden) return requestFrame(callback);
    const id = --nextId;
    timers.set(id, setTimeout(() => {
      timers.delete(id);
      callback(performance.now());
    }, 16));
    return id;
  };
  window.cancelAnimationFrame = id => {
    if (id >= 0) return cancelFrame(id);
    clearTimeout(timers.get(id));
    timers.delete(id);
  };
})();
""" + source
bootstrap.write_text(source)

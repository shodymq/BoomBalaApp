from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


class PreviewHandler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header(
            "Content-Security-Policy",
            "default-src 'self' data: blob:; "
            "script-src 'self' 'unsafe-inline' 'unsafe-eval' blob:; "
            "style-src 'self' 'unsafe-inline'; "
            "connect-src 'self' blob:; "
            "worker-src 'self' blob:; "
            "frame-src 'none'; object-src 'none'; base-uri 'self'",
        )
        super().end_headers()


if __name__ == "__main__":
    web_root = Path(__file__).resolve().parents[2] / "build" / "web"
    if not (web_root / "main.dart.js").is_file():
        raise SystemExit("Build the local auth preview first. See README.md.")
    handler = partial(PreviewHandler, directory=str(web_root))
    with ThreadingHTTPServer(("127.0.0.1", 8766), handler) as server:
        print("Local auth preview: http://127.0.0.1:8766", flush=True)
        server.serve_forever()

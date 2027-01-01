#!/usr/bin/env python3
"""Serves this folder on http://localhost:8000 with the headers WebAssembly threads need (COOP/COEP)."""
import http.server
import sys


class Handler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        super().end_headers()


port = int(sys.argv[1]) if len(sys.argv) > 1 else 8000
print(f"http://localhost:{port}/")
http.server.ThreadingHTTPServer(("", port), Handler).serve_forever()

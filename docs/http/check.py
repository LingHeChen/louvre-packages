#!/usr/bin/env python3
"""Real local HTTP requests, deterministic completion order, no external services."""
from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from threading import Event, Thread
from urllib.parse import parse_qs, urlsplit

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "scripts"))
from verify import CLI, MAC, REGISTRY, SUFFIX, check, command, profile


def verify():
    received, release, finished, complete = Event(), Event(), Event(), Event()
    hits = Counter()

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def respond(self, ok, body=""):
            data = body.encode()
            self.send_response(200 if ok else 503)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            url = urlsplit(self.path)
            if url.path == "/ready":
                return self.respond(received.wait(5))
            if url.path == "/sent":
                return self.respond(finished.wait(5))
            if url.path == "/done":
                complete.set()
                return self.respond(True)
            if url.path != "/items":
                return self.respond(False)
            name = parse_qs(url.query)["key"][0]
            hits[name] += 1
            if name == "old":
                received.set()
                try:
                    self.respond(release.wait(6), "stale")
                except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
                    pass  # Closing the old request's socket is a valid cancellation.
                finally:
                    finished.set()
            else:
                self.respond(name != "retry" or hits[name] > 1, f"{name}-{hits[name]}")
                if name == "current":
                    release.set()

    if not CLI:
        raise SystemExit("Set LOUVRE to a prebuilt desktop CLI")
    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server, tempfile.TemporaryDirectory() as tmp:
        host = f"http://127.0.0.1:{server.server_port}"
        root = Path(tmp).resolve()
        env = profile(root)
        env["API_URL"] = host
        (root / "src").mkdir()
        shutil.copyfile(HERE / "query.luau", root / "src/main.luau")
        (root / "louvre.toml").write_text(
            'entry = "src/main.luau"\n[package]\nname="Local Query"\n[env]\npublic=["API_URL"]\n'
            f'[env.defaults]\nAPI_URL="{host}"\n[permissions]\nnetwork=["{host}"]\n', encoding="utf-8")
        command([CLI, "add", "query", "--offline", "--registry", REGISTRY], root, env)
        command([CLI, "add", "http", "--offline", "--native"], root, env)
        if "LUAU_ANALYZE" in env:
            command([CLI, "check", "--types"], root, env)
        binary = root / ("LocalQuery" + SUFFIX)
        command([CLI, "build", "-o", binary], root, env)
        exe = binary / "Contents/MacOS/LouvreRuntime" if MAC else binary
        runner = Thread(target=server.serve_forever, daemon=True)
        runner.start()
        try:
            for cmd in ([CLI, "run", "."], [exe]):
                for event in (received, release, finished, complete):
                    event.clear()
                hits.clear()
                result = subprocess.run(cmd, cwd=root, env=env, timeout=35, capture_output=True)
                check(result.returncode == 0 and complete.is_set(), (hits, result.stdout[-500:], result.stderr[-500:]))
                check(hits == {"old": 1, "current": 3, "retry": 2}, hits)
                print(f"HTTP · coalesced, cancelled, cached, refreshed, invalidated and retried · {dict(hits)}")
        finally:
            release.set()
            server.shutdown()
            runner.join(timeout=3)


if __name__ == "__main__":
    verify()

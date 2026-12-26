"""Integration harness for the actual isolated worker protocol."""
import json
import os
from pathlib import Path
import subprocess
import sys
from time import monotonic, sleep

ROOT = Path(__file__).resolve().parents[1]


class Worker:
    def __init__(self, name, folder=Path(os.environ.get("WORKER_DIR", ROOT / "target/release"))):
        extension = ".exe" if sys.platform == "win32" else ""
        exe = folder / ("louvre-" + name + extension)
        self.process = subprocess.Popen([exe], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.seq = 0

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.process.stdin.close()
        try:
            self.process.wait(timeout=10)
        finally:
            if self.process.poll() is None:
                self.process.kill()
                self.process.wait()
            self.process.stdout.close()
        if self.process.returncode:
            raise RuntimeError(f"worker exit {self.process.returncode}")

    def rpc(self, method, params):
        self.seq += 1
        request = dict(protocol=1, method=method, id=self.seq, params=params)
        raw = json.dumps(request, ensure_ascii=False, default=str).encode("utf8")
        self.process.stdin.write(raw + b"\n")
        self.process.stdin.flush()
        reply = json.loads(self.process.stdout.readline())
        if reply["protocol"] != 1 or reply["id"] != self.seq:
            raise RuntimeError("reply mismatch")
        outcome = reply["outcome"]
        if "error" in outcome:
            raise RuntimeError(outcome["error"])
        return outcome["ok"]

    def call(self, op, **params):
        job = self.rpc("start", dict(op=op, **params))
        deadline = monotonic() + 60
        last = 0
        while monotonic() < deadline:
            reply = self.rpc("poll", job)
            if reply["status"] == "done":
                return reply["result"]
            if reply["status"] == "error":
                raise RuntimeError(reply["error"])
            if not last <= reply["progress"] <= 100:
                raise RuntimeError("invalid progress")
            last = reply["progress"]
            sleep(0.004)
        self.rpc("cancel", job)
        raise TimeoutError(op)

    def rejects(self, op, **params):
        try:
            self.call(op, **params)
        except RuntimeError as error:
            return str(error)
        raise AssertionError(f"{op} succeeded unexpectedly")

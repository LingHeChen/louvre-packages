#!/usr/bin/env python3
"""Verify persisted state across fresh application processes, without Rust."""
import json
from pathlib import Path
import shutil
import tempfile

from verify import CLI, MAC, REGISTRY, ROOT, SUFFIX, check, command, profile


def exercise():
    with tempfile.TemporaryDirectory(prefix="louvre-storage-") as tmp:
        home = Path(tmp).resolve()
        env = profile(home)
        work = home / "project"
        (work / "src").mkdir(parents=True)
        shutil.copyfile(ROOT / "examples/shared/src/samples.luau", work / "src/samples.luau")
        shutil.copyfile(ROOT / "tests/storage/roundtrip.luau", work / "src/main.luau")
        (work / "louvre.toml").write_text(
            'entry="src/main.luau"\n[package]\nname="Recovery"\n'
            'identifier="org.louvre-ui.packages.recovery"\n[env]\nallow=["MODE"]\n', encoding="utf-8")
        command([CLI, "add", "statekit", "--offline", "--registry", REGISTRY], work, env)
        if env.get("LUAU_ANALYZE"):
            command([CLI, "check", "--types"], work, env)
        app = home / ("Recovery" + SUFFIX)
        command([CLI, "build", "-o", app], work, env)
        shutil.rmtree(work)
        exe = app / "Contents/MacOS/LouvreRuntime" if MAC else app
        for mode in ("save", "load", "clear", "empty"):
            log = command([exe], home, dict(env, MODE=mode))
            records = list(Path(env["LOUVRE_HOME"]).rglob("store.json"))
            check(len(records) == 1, (mode, records, log))
            data = json.loads(records[0].read_bytes())
            check(data.get("completed") == mode, (mode, log))
            if mode in ("save", "load"):
                entry = data["recovery"]
                check(entry["version"] == 2 and set(entry["values"]) == {"area", "marks", "notes"}, entry)
                check(entry["values"]["notes"]["A-102"] == "改用棉线。", entry)
            else:
                check("recovery" not in data, data)
        print("Statekit · fresh save, restore, clear and missing record · 4 standalone launches")


if __name__ == "__main__":
    exercise()

#!/usr/bin/env python3
"""Build the headless CLI and enforce same-host package validation."""
from pathlib import Path
import os
import shutil
import subprocess
import sys
import tomllib

from pack import current_target

ROOT = Path(__file__).resolve().parents[1]
FRAMEWORK = ROOT / "target/framework"


def run(*args, cwd=ROOT):
    print("+", *args, flush=True)
    subprocess.run(args, cwd=cwd, check=True)


def main(platform):
    if current_target() != platform:
        raise RuntimeError(f"{platform} validation requires a native runner")
    workspace = tomllib.loads((ROOT / "Cargo.toml").read_text(encoding="utf-8"))["workspace"]
    expected = workspace["dependencies"]["louvre-ui"]["rev"]
    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=FRAMEWORK, text=True).strip()
    if commit != expected:
        raise RuntimeError("use the framework revision pinned by Cargo.toml")
    suffix = ".exe" if os.name == "nt" else ""
    names = sorted(p.parent.name for p in ROOT.glob("extensions/*/Cargo.toml"))
    crates = [arg for name in names for arg in ("-p", "louvre-" + name)]
    run("cargo", "build", "--locked", "--release", *crates)
    for test in ("documents", "workbooks", "files"):
        run(sys.executable, "-B", f"scripts/{test}.py")
    run("cargo", "build", "--locked", "--release", "-p", "louvre-regex", "-p", "louvre-sqlite", cwd=FRAMEWORK)
    os.environ["LOUVRE_NATIVE_DIR"] = str(FRAMEWORK / "target/release")
    run("cargo", "build", "--locked", "-p", "louvre-cli", "--bin", "louvre", cwd=FRAMEWORK)
    os.environ["LOUVRE"] = str(FRAMEWORK / "target/debug" / ("louvre" + suffix))
    run(sys.executable, "-B", "scripts/pack.py", "--workers", "target/release")
    run(sys.executable, "-B", "scripts/verify.py", "--headless")
    run(sys.executable, "-B", "scripts/readmes.py")
    verified = ROOT / "target/verified-workers"
    verified.mkdir(exist_ok=True)
    for name in names:
        shutil.copy2(ROOT / "target/release" / ("louvre-" + name + suffix), verified)


if __name__ == "__main__":
    main(sys.argv[1])

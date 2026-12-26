#!/usr/bin/env python3
"""Assemble a local Louvre registry from source and explicitly selected workers."""
import argparse
import hashlib
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
import tomllib

ROOT = Path(__file__).resolve().parents[1]
CLI = os.environ.get("LOUVRE", "louvre")
TARGETS = ("macos-arm64", "macos-x64", "linux-x64", "windows-x64")


def current_target():
    system = {"darwin": "macos", "win32": "windows", "linux": "linux"}[sys.platform]
    machine = platform.machine().lower()
    arch = {"arm64": "arm64", "aarch64": "arm64", "x86_64": "x64", "amd64": "x64"}[machine]
    return f"{system}-{arch}"


def package(args):
    cli = shutil.which(CLI)
    if not cli:
        raise SystemExit("Set LOUVRE to the installed louvre binary")
    targets = TARGETS if args.universal else (current_target(),)
    manifests = sorted(ROOT.glob("packages/*/package.toml"))
    if args.workers:
        manifests += sorted(ROOT.glob("extensions/*/package/package.toml"))
    dest = args.out.resolve()
    dest.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="louvre-registry-", dir=dest) as tmp:
        stage = Path(tmp)
        records = []
        files = []
        for manifest in manifests:
            data = tomllib.loads(manifest.read_text(encoding="utf-8"))
            name, version = data["name"], data["version"]
            folder = manifest.parent
            if "native" in data:
                folder = stage / name
                shutil.copytree(manifest.parent, folder, ignore=shutil.ignore_patterns("bin"))
                native = data["native"]
                binary = native["binaries"]
                content = manifest.read_text(encoding="utf-8").split("[native.binaries]")[0]
                content += "[native.binaries]\n"
                for target in targets:
                    path = binary[target]
                    content += f'{target} = "{path}"\n'
                    exe = folder / path
                    exe.parent.mkdir(parents=True, exist_ok=True)
                    source = args.workers / ("worker-" + target) if args.universal else args.workers
                    shutil.copyfile(source / exe.name, exe)
                (folder / "package.toml").write_bytes(content.encode())
            archive = stage / f"{name}-{version}.lvpk"
            record = subprocess.check_output([cli, "pack", folder, "-o", archive], encoding="utf-8")
            meta = tomllib.loads(record)["package"][0]
            if meta["file"] != archive.name or meta["sha256"] != digest(archive):
                raise RuntimeError(f"unexpected archive metadata for {name}")
            print(f"{name:12}{version:10}{archive.stat().st_size:10,} bytes")
            records.append(record.strip())
            files.append(archive)
        registry = stage / "registry.toml"
        registry.write_bytes(("format = 1\n\n" + "\n\n".join(records) + "\n").encode())
        files.append(registry)
        sums = stage / "SHA256SUMS"
        sums.write_bytes("".join(f"{digest(f)}  {f.name}\n" for f in files).encode())
        for path in [*files, sums]:
            path.replace(dest / path.name)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--workers", type=Path, help="directory containing reviewed release binaries")
    parser.add_argument("--universal", action="store_true", help="assemble four worker-PLATFORM subdirectories")
    parser.add_argument("--out", type=Path, default=ROOT / "dist")
    options = parser.parse_args()
    if options.universal and not options.workers:
        parser.error("--universal requires --workers")
    package(options)

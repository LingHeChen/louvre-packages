#!/usr/bin/env python3
"""Offline consumer test. Never calls Cargo, even when testing native packages."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import tomllib

ROOT = Path(__file__).resolve().parents[1]
REGISTRY = ROOT / "dist" / "registry.toml"
CLI = shutil.which(os.environ.get("LOUVRE", "louvre"))
WINDOWS = sys.platform == "win32"
MAC = sys.platform == "darwin"
SUFFIX = ".app" if MAC else ".exe" if WINDOWS else ""


def check(ok, message):
    if not ok:
        raise RuntimeError(message)


def command(argv, cwd, env, expected=True):
    result = subprocess.run(argv, cwd=cwd, env=env, encoding="utf-8", errors="replace",
                            capture_output=True, timeout=180)
    check((result.returncode == 0) == expected,
          f"{argv[1:]} exit {result.returncode}\n{result.stdout[-500:]}\n{result.stderr[-1800:]}")
    return result.stdout


def profile(root):
    env = {key: value for key, value in os.environ.items()
           if not key.upper().startswith(("LOUVRE_", "CARGO", "RUST", "GH_", "GITHUB_"))}
    env["CARGO_HOME"] = str(root / "no-cargo")
    env["RUSTUP_HOME"] = str(root / "no-rustup")
    env["LOUVRE_HOME"] = str(root / "home")
    # os.environ is case insensitive on Windows, but its plain dict copy is not.
    env["PATH"] = str(Path(os.environ["SYSTEMROOT"]) / "System32") if WINDOWS else "/usr/bin:/bin:/usr/sbin:/sbin"
    # macOS provides a cargo shim in /usr/bin. Substitute failing probes.
    tools = root / "no-rust"
    tools.mkdir()
    if not WINDOWS:
        for program in ("cargo", "rustc"):
            exe = tools / program
            exe.write_text('#!/bin/sh\necho "unexpected toolchain invocation" >&2\nexit 97\n')
            exe.chmod(0o755)
        env["PATH"] = str(tools) + os.pathsep + env["PATH"]
    return env


def verify(headless=False):
    if not CLI:
        raise SystemExit("Set LOUVRE to a precompiled CLI")
    items = tomllib.loads(REGISTRY.read_text(encoding="utf-8"))["package"]
    with tempfile.TemporaryDirectory(prefix="louvre-offline-") as tmp:
        root = Path(tmp).resolve()
        dev = root / "dev"
        dist = root / "apps"
        dev.mkdir()
        dist.mkdir()
        env = profile(dev)
        cli = dev / ("louvre.exe" if WINDOWS else "louvre")
        shutil.copy2(CLI, cli)
        run = lambda cwd, *args: command([cli, *args], cwd, env)
        replay = "--replay" in run(dev, "help")
        if not replay and os.getenv("REQUIRE_REPLAY"):
            raise RuntimeError("expected a CLI with inspect --replay")
        repo = dev / "registry"
        repo.mkdir()
        shutil.copyfile(REGISTRY, repo / REGISTRY.name)
        available = set()
        for item in items:
            path = REGISTRY.parent / item["file"]
            check(hashlib.sha256(path.read_bytes()).hexdigest() == item["sha256"], path.name)
            shutil.copyfile(path, repo / path.name)
            available.add(item["name"])
        apps = []
        used = set()
        for manifest in sorted(ROOT.glob("examples/*/louvre.toml")):
            config = tomllib.loads(manifest.read_text(encoding="utf-8"))
            name = manifest.parent.name
            native = set(config.get("native-dependencies", {}))
            libraries = set(config["dependencies"])
            bundled = native & {"sqlite", "regex"}
            deps = (native - bundled) | libraries
            if not deps <= available:
                check(bool(native) and not any(item["native"] for item in items), f"missing {deps-available}")
                continue
            used |= deps
            work = dev / name
            shutil.copytree(manifest.parent / "src", work / "src")
            # Keep the example's declared permissions and package metadata.
            lines = []
            skip = False
            for line in manifest.read_text(encoding="utf-8").splitlines():
                if line.startswith("["):
                    skip = line in ("[dependencies]", "[native-dependencies]")
                if not skip:
                    lines.append(line)
            (work / "louvre.toml").write_text("\n".join(lines)+"\n", encoding="utf-8")
            for key in sorted(bundled):
                run(work, "add", key, "--native", "--offline")
            for key in sorted(deps):
                flags = ["--native"] if key in native else []
                run(work, "add", key, *flags, "--offline", "--registry", "../registry/registry.toml")
            lock = (work / "louvre.lock").read_bytes()
            shutil.rmtree(work / ".louvre")
            run(work, "sync", "--locked", "--offline")
            run(work, "check", *(["--types"] if "LUAU_ANALYZE" in env else []))
            case = manifest.with_name("replay.json")
            if replay and case.exists():
                scene = json.loads(run(work, "inspect", "--json", "--replay", case))
                check(scene["nodes"], f"empty scene for {name}")
            if replay and os.getenv("VERIFY_FILES"):
                if name == "orders":
                    from orders import validate
                    validate(work, cli, env)
                elif name == "documents":
                    from document_app import check as documents
                    documents(work, cli, env)
                elif name == "files":
                    from file_app import check as files
                    files(work, cli, env)
            if headless:
                check(lock == (work / "louvre.lock").read_bytes(), f"changed lock in {name}")
                print(f"{name} · restored and checked headlessly")
                continue
            report = json.loads(run(work, "analyze", "--json"))
            check(not report["fallbacks"], (name, report["fallbacks"]))
            app = dist / (name + SUFFIX)
            run(work, "build", "-o", app)
            check(lock == (work / "louvre.lock").read_bytes(), f"changed lock in {name}")
            apps.append((name, app, deps))
            print(f"{name} · {report['output']['template']} · {report['totals']['removed_functions']} functions removed")
        check(used == available, f"untested packages {available-used}")
        shutil.rmtree(dev)
        clean = profile(root)
        for name, app, deps in apps:
            binary = app / "Contents/MacOS/LouvreRuntime" if MAC else app
            if MAC:
                command(["/usr/bin/codesign", "--verify", "--strict", app], root, clean)
            result = command([binary, "--louvre-check"], root, clean)
            check("nodes" in result, f"{name} standalone failed")
            check(json.loads(command([binary, "--louvre-inspect"], root, clean))["nodes"], name)
            licenses = command([binary, "--louvre-licenses"], root, clean)
            check("MITNC-1.0" in licenses, f"{name} licenses")
            for item in items:
                if item["native"]:
                    notice = "Third-party notices for louvre-" + item["name"]
                    check((notice in licenses) == (item["name"] in deps), (name, notice))
        print(f"{len(available)} archives · {len(apps)} standalone apps · replay {replay}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--headless", action="store_true", help="check the consumer and UI without the desktop build step")
    verify(parser.parse_args().headless)

#!/usr/bin/env python3
"""Opt-in check of a reviewed, full GitHub commit, including five Cargo builds."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import tomllib

import document_app
import file_app
import orders
from catalog import NATIVE, verify_catalog
from verify import CLI, MAC, ROOT, SUFFIX, check, command, profile

REPO = "LingHeChen/louvre-packages"


def manifest(revision):
    sections = ['entry = "src/main.luau"', '[package]', 'name = "SourceProbe"',
                '[permissions]', 'dialog = true', 'shell = true']
    for folder, section in (("packages", "dependencies"), ("extensions", "native-dependencies")):
        sections.append(f"[{section}]")
        for path in sorted((ROOT / folder).iterdir()):
            if not (path / ("package.toml" if folder == "packages" else "package/package.toml")).is_file():
                continue
            sections.append(f'{path.name} = {{ github = "{REPO}", mode = "source", '
                            f'rev = "{revision}", subdir = "{folder}/{path.name}" }}')
    return "\n".join(sections) + "\n"


def shared(work, cli, env):
    replay = ROOT / "examples/shared/replay.json"
    frame = command([cli, "inspect", "--json", "--replay", replay], work, env)
    check(json.loads(frame)["nodes"], "shared state replay")


def verify(revision, links=None, gui=False):
    if not CLI:
        raise SystemExit("Set LOUVRE to the desktop CLI")
    if not re.fullmatch("[a-f0-9]{40}", revision):
        raise SystemExit("Use a full, reviewed GitHub commit ID")
    with tempfile.TemporaryDirectory(prefix="louvre-source-") as temp:
        folder = Path(temp).resolve()
        work = folder / "project"
        work.mkdir()
        (work / "louvre.toml").write_text(manifest(revision), encoding="utf-8")
        (work / "src").mkdir()
        (work / "src/main.luau").write_text('return require("ui").Text{text="OK"}\n', encoding="utf-8")
        isolated = profile(folder)
        build = dict(os.environ, LOUVRE_HOME=isolated["LOUVRE_HOME"])
        subprocess.run([CLI, "sync", "--allow-native"], env=build, cwd=work, check=True, timeout=2100)
        lock = (work / "louvre.lock").read_bytes()
        records = tomllib.loads(lock.decode())["package"]
        verify_catalog(records)
        check(all(r["mode"] == "source" and r["commit"] == revision for r in records), "unlocked dependency")
        hashes = {r["tree_sha256"] for r in records}
        check(len(hashes) == 1 and len(next(iter(hashes))) == 64, "invalid tree identity")
        check(len(list((work / ".louvre/builds").glob("*.worker"))) == len(NATIVE), "missing compiled workers")
        command([CLI, "sync", "--locked", "--offline"], work, isolated)
        check(lock == (work / "louvre.lock").read_bytes(), "offline sync modified lock")
        apps = []
        for project, validation, expected in (
            ("orders", orders.validate, ["xlsx"]),
            ("documents", document_app.check, ["docx", "pptx"]),
            ("files", file_app.check, ["archive", "filekit"]),
            ("shared", shared, []),
        ):
            shutil.rmtree(work / "src")
            shutil.copytree(ROOT / "examples" / project / "src", work / "src")
            command([CLI, "check"], work, isolated)
            info = json.loads(command([CLI, "analyze", "--json"], work, isolated))
            check(not info["fallbacks"] and sorted(info["native"]) == expected, project)
            validation(work, CLI, isolated)
            app = folder / (project + SUFFIX)
            command([CLI, "build", "-o", app], work, isolated)
            apps.append(app)
            totals = info["totals"]
            print(f"{project} · {totals['packages_before']} → {totals['packages_after']} packages · {expected}")
        if links:
            sys.path.insert(0, str(ROOT / "docs/measurements"))
            import linked
            linked.build(work, folder / "modes", build)
            check(lock == (work / "louvre.lock").read_bytes(), "linking modified lock")
        shutil.rmtree(work)
        shutil.rmtree(isolated["LOUVRE_HOME"], ignore_errors=True)
        if links:
            linked.verify(folder / "modes", revision, links, gui)
        for app in apps:
            exe = app / "Contents/MacOS/LouvreRuntime" if MAC else app
            check(json.loads(command([exe, "--louvre-inspect"], folder, isolated))["nodes"], app)
        print(f"All {len(records)} GitHub sources at {revision} · tree {next(iter(hashes))} · "
              f"{len(apps)} standalone applications")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("revision", help="review this commit before authorizing its native build scripts")
    parser.add_argument("--links", type=Path, help="measure auto, size and five linked libraries, saving JSON")
    parser.add_argument("--gui", action="store_true", help="also open and drive the three desktop builds")
    args = parser.parse_args()
    if args.gui and not args.links:
        parser.error("--gui requires --links")
    verify(args.revision, args.links, args.gui)

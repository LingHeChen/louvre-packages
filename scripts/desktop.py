#!/usr/bin/env python3
"""Test native release CLIs and the universal registry, without publishing."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile

from pack import current_target, architecture
from verify import ROOT, MAC, WINDOWS, SUFFIX, check, command, profile


def extract_cli(directory, output):
    extension = ".zip" if WINDOWS else ".tar.gz"
    files = list(directory.glob(f"louvre-ui-*-{current_target()}{extension}"))
    check(len(files) == 1, f"expected one CLI archive for {current_target()}")
    if WINDOWS:
        with zipfile.ZipFile(files[0]) as file:
            file.extractall(output)
    else:
        with tarfile.open(files[0]) as file:
            file.extractall(output, filter="data")
    roots = list(output.glob("louvre-ui-*"))
    check(len(roots) == 1 and roots[0].is_dir(), "invalid CLI layout")
    return roots[0]


def check_window(tools, cli):
    # Reuse the framework's OS window probes from the validated CLI archive.
    sys.path.insert(0, str(tools / "scripts"))
    from smoke_cli import window
    with tempfile.TemporaryDirectory(prefix="louvre-visible-") as tmp:
        home = Path(tmp).resolve()
        probe = home / "visible"
        if MAC:
            subprocess.run(["swiftc", tools / "scripts/visible.swift", "-o", probe], check=True)
        env = profile(home)
        project = home / "demo"
        (project / "src").mkdir(parents=True)
        (project / "louvre.toml").write_text('entry = "src/main.luau"\n[dependencies]\n'
                                             'kit = { path = "../packages/kit" }\n', encoding="utf-8")
        shutil.copytree(ROOT / "packages/kit", home / "packages/kit")
        entry = project / "src/main.luau"
        code = ('local ui=require("ui")\nlocal kit=require("kit")\n'
                'return ui.app{title="Package Preview",width=500,height=260,'
                'root=kit.Button{id="button",text="Ready"}}\n')
        entry.write_text(code, encoding="utf-8")
        command([cli, "sync", "--offline"], project, env)
        with window([cli, "dev", project], home, env, "Package Preview", probe) as wait:
            wait("Package Preview", "Watching ")
            entry.write_text('error("expected-reload-failure")\n', encoding="utf-8")
            wait("Package Preview", "expected-reload-failure")
            entry.write_text(code.replace("Package Preview", "Updated Preview"), encoding="utf-8")
            wait("Updated Preview", "Reloaded · Updated Preview")
        binary = home / ("Preview" + SUFFIX)
        command([cli, "build", "-o", binary], project, env)
        shutil.rmtree(project)
        shutil.rmtree(home / "packages")
        exe = binary / "Contents/MacOS/LouvreRuntime" if MAC else binary
        with window([exe], home, env, "Updated Preview", probe):
            print("Visible window · broken edit, same-process recovery and standalone launch verified", flush=True)


def run(*args, env):
    print("+", *args, flush=True)
    subprocess.run([sys.executable, "-B", "-u", *args], cwd=ROOT, env=env, check=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("platform")
    parser.add_argument("revision")
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--archive", type=Path)
    source.add_argument("--tools", type=Path)
    parser.add_argument("--gui", action="store_true", help="probe real desktop windows and hot reload")
    parser.add_argument("--github", action="store_true", help="also compile the reviewed GitHub sources")
    parser.add_argument("--links", action="store_true", help="also build and measure the five-worker application")
    args = parser.parse_args()
    if args.links and not args.github:
        parser.error("--links requires --github")
    check(args.platform == current_target(), f"unexpected host {current_target()}")
    with tempfile.TemporaryDirectory(prefix="louvre-cli-") as tmp:
        tools = args.tools.resolve() if args.tools else extract_cli(args.archive.resolve(), Path(tmp))
        cli = tools / ("louvre.exe" if WINDOWS else "louvre")
        architecture(args.platform, cli)
        env = dict(os.environ, LOUVRE=str(cli), REQUIRE_REPLAY="1", VERIFY_FILES="1")
        if env.get("LUAU_ANALYZE"):
            run("scripts/check_types.py", env=env)
        run("scripts/readmes.py", env=env)
        run("scripts/verify.py", env=env)
        run("scripts/measure.py", "--out", "target/downloads/measure-" + args.platform + ".json", env=env)
        run("docs/measurements/imports.py", "--require-compact",
            "--out", "target/downloads/imports-" + args.platform + ".json", env=env)
        if args.gui:
            check_window(tools, cli)
            run("docs/http/check.py", env=env)
            run("scripts/state_storage.py", env=env)
        if args.github:
            extra = []
            if args.links:
                extra = ["--links", "target/downloads/linked-" + args.platform + ".json"]
                if args.gui:
                    extra.append("--gui")
            run("scripts/github_source.py", args.revision, *extra, env=env)
        run("scripts/sdk.py", tools, "--revision", args.revision, env=env)


if __name__ == "__main__":
    main()

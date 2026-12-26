#!/usr/bin/env python3
"""Assemble and re-open a native, offline developer kit. Never publishes it."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import tomllib

from catalog import EXAMPLES, LUAU, NATIVE, verify_catalog
from documents import slides, word
from orders import fixture
from pack import architecture, current_target, digest, TARGETS
from verify import MAC, REGISTRY, ROOT, SUFFIX, WINDOWS, check, command, profile

EXT = ".exe" if WINDOWS else ""
SDK = tomllib.loads((ROOT / "Cargo.toml").read_text(encoding="utf-8"))["workspace"]["dependencies"]["louvre-ui"]["rev"]


def copy(source, destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, destination)
    destination.chmod(0o644)


def tracked(root):
    paths = subprocess.check_output(["git", "ls-files", "-z", "--", "packages", "examples", "extensions/*/package/*"],
                                    cwd=ROOT)
    for item in paths.split(b"\0"):
        if item:
            relative = Path(item.decode())
            check(not (ROOT / relative).is_symlink(), relative)
            copy(ROOT / relative, root / relative)
    copy(ROOT / "LICENSE", root / "LICENSE")
    copy(ROOT / "docs/START.md", root / "README.md")
    check({p.parent.parent.name for p in root.glob("extensions/*/package/types.luau")} == NATIVE,
          "missing native declarations")
    check({p.parent.name for p in root.glob("packages/*/types.luau")} == LUAU, "missing Luau declarations")


def registry(root):
    packages = tomllib.loads(REGISTRY.read_text(encoding="utf-8"))["package"]
    verify_catalog(packages)
    expected = {REGISTRY.name: digest(REGISTRY)}
    for package in packages:
        name = package["file"]
        check(name == f'{package["name"]}-{package["version"]}.lvpk' and Path(name).name == name, name)
        path = REGISTRY.parent / name
        check(digest(path) == package["sha256"], name)
        if package["native"]:
            check(set(json.loads(path.read_bytes())["executables"]) == set(TARGETS), name)
        expected[name] = package["sha256"]
    sums = REGISTRY.with_name("SHA256SUMS")
    lines = sums.read_text(encoding="utf-8").splitlines()
    check(len(lines) == len(expected) and set(lines) == {f"{h}  {n}" for n, h in expected.items()}, "registry sums")
    for name in [*expected, sums.name]:
        copy(REGISTRY.parent / name, root / "dist" / name)


def prepare(root, tools, revision, scratch):
    root.mkdir()
    tracked(root)
    registry(root)
    for name in ("louvre" + EXT, "louvre-ui" + EXT):
        architecture(current_target(), tools / name)
        copy(tools / name, root / name)
        (root / name).chmod(0o755)
    for name in ("LICENSE", "NOTICE.md", "THIRD_PARTY.txt"):
        copy(tools / name, root / "licenses/framework" / name)
    sample = root / "samples"
    sample.mkdir()
    fixture(sample / "年末订单.xlsx")
    word(sample / "财务说明.docx")
    slides(sample / "演讲稿.pptx")
    env = profile(scratch)
    cli = root / ("louvre" + EXT)
    check("--replay" in command([cli, "help"], root, env), "requires the development CLI")
    for spec in sorted(root.glob("examples/*/louvre.toml")):
        example = spec.parent
        # Produce fresh lockfiles without installing packages or granting permissions.
        prior = example / "louvre.lock"
        pinned = prior.read_bytes() if prior.exists() else None
        command([cli, "lock", example, "--offline"], root, env)
        if pinned is not None:
            check(pinned == prior.read_bytes(), f"changed checked-in lock for {example.name}")
        check(not (example / ".louvre").exists(), "unexpected cache in kit")
    # Native workers depend on the Rust SDK. The consumer CLI can pick up
    # later packaging fixes without changing the registry or its lockfiles.
    framework = os.getenv("LOUVRE_CLI_REVISION")
    if framework is not None:
        check(re.fullmatch(r"[a-f0-9]{40}", framework), "provide the full CLI revision")
    build = dict(platform=current_target(), packages=revision, framework=framework, sdk=SDK,
                 cli_sha256=digest(cli), registry_sha256=digest(REGISTRY))
    (root / "BUILD.json").write_bytes((json.dumps(build, indent=2) + "\n").encode())


def exercise(root, scratch):
    scratch.mkdir()
    env = profile(scratch)
    cli, legacy = (root / (n + EXT) for n in ("louvre", "louvre-ui"))
    check(command([legacy, "--version"], root, env).startswith("louvre-ui "), "legacy CLI")
    check(digest(cli) == json.loads((root / "BUILD.json").read_bytes())["cli_sha256"], "CLI changed in archive")
    manifests = sorted(root.glob("examples/*/louvre.toml"))
    check({p.parent.name for p in manifests} == EXAMPLES, "incomplete example set")
    for spec in manifests:
        example = spec.parent
        command([cli, "sync", example, "--offline", "--locked", "--allow-native"], root, env)
        check("nodes" in command([cli, "run", "check", "--project", example], root, env), example.name)
        case = example / "replay.json"
        frame = json.loads(command([cli, "inspect", example, "--replay", case, "--json"], root, env))
        check(frame["nodes"], example.name)
    command([cli, "new", "demo"], root, env)
    for name in ("kit", "icons", "xlsx"):
        flags = ["--native"] if name == "xlsx" else []
        command([cli, "add", name, "--project", "demo", "--registry", "../dist/registry.toml",
                 "--offline", *flags], root, env)
    check("xlsx@" in command([cli, "tree", "demo"], root, env), "registry install")
    samples = re.findall(r"```luau\n(.*?)\n```", (ROOT / "README.md").read_text(encoding="utf-8"), re.S)
    check(len(samples) == 1, "expected a single inbox example in README")
    (root / "demo/src/main.luau").write_text(samples[0], encoding="utf-8")
    steps = [{"op": "expect", "id": "count", "text": "已添加 0 项"},
             {"op": "press", "id": "add"}, {"op": "press", "id": "add"},
             {"op": "expect", "id": "count", "text": "已添加 2 项"}]
    replay = scratch / "inbox.json"
    replay.write_text(json.dumps(steps, ensure_ascii=False), encoding="utf-8")
    check(json.loads(command([cli, "inspect", "demo", "--replay", replay, "--json"], root, env))["nodes"],
          "README quick start")
    app = scratch / ("orders" + SUFFIX)
    command([cli, "build", "examples/orders", "-o", app], root, env)
    exe = app / "Contents/MacOS/LouvreRuntime" if MAC else app
    check("nodes" in command([exe, "--louvre-check"], scratch, env), "SDK app failed")
    print(f"Extracted kit · both CLI names · {len(manifests)} locked projects · independent install · standalone app OK")


def assemble(tools, revision, output):
    check(re.fullmatch(r"[a-f0-9]{40}", revision), "provide a full source commit")
    name = f"louvre-packages-dev-{revision[:7]}-{current_target()}"
    output = output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="louvre-kit-") as temp:
        parent = Path(temp).resolve()
        root = parent / name
        prepare(root, tools, revision, parent)
        archive = Path(shutil.make_archive(str(parent / name), "zip" if WINDOWS else "gztar", parent, name))
        dest = parent / "全新目录 with spaces"
        shutil.unpack_archive(archive, dest)
        exercise(dest / name, parent / "consumer")
        final = output / archive.name
        shutil.copyfile(archive, final)
        (output / (archive.name + ".sha256")).write_bytes(f"{digest(final)}  {archive.name}\n".encode())
        print(final.name, final.stat().st_size, "bytes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("tools", type=Path, help="directory of the trusted, extracted Louvre desktop CLI")
    parser.add_argument("--revision", default=subprocess.check_output(["git", "rev-parse", "HEAD"], text=True, cwd=ROOT).strip())
    parser.add_argument("--output", type=Path, default=ROOT / "target/downloads")
    args = parser.parse_args()
    assemble(args.tools.resolve(), args.revision, args.output)

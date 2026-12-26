#!/usr/bin/env python3
"""Build one minimal, independently launchable consumer per package and mode."""
import argparse
import base64
import json
from pathlib import Path
import shutil
import tempfile
import tomllib

from pack import current_target, digest
from verify import CLI, MAC, REGISTRY, ROOT, SUFFIX, WINDOWS, check, command, profile


# Exercise a direct public export, without requesting access to a real file or
# launching a worker during startup. File round trips are covered by verify.py.
EXPORTS = {
    "archive": "list", "datagrid": "new", "docx": "read", "filekit": "scan",
    "forms": "new", "history": "new", "jobs": "new", "pptx": "read",
    "query": "new", "statekit": "define", "testkit": "equal", "treeview": "new", "xlsx": "open",
}
VIEWS = {
    "kit": 'p.Button{id="example",text="OK"}',
    "charts": 'p.Sparkline{values={1,3,2},label="Example"}',
    "icons": 'ui.Row{p.folder(),p.search()}',
}


def probe(name):
    source = 'local ui=require("ui")\n'
    if name:
        source += f'local p=require("{name}")\n'
        if name in EXPORTS:
            source += f'assert(type(p.{EXPORTS[name]})=="function")\n'
    return source + "return " + VIEWS.get(name, 'ui.Text{id="example",text="OK"}') + "\n"


def disk_size(path):
    if path.is_file():
        return path.stat().st_size
    return sum(p.stat().st_size for p in path.rglob("*") if p.is_file() and not p.is_symlink())


def applications(folder, cli, env, items):
    # Keep the registry, app name, user code and declared dependencies fixed
    # between the two runs. Only the optimizer flag changes.
    data = []
    registry = folder / "registry"
    registry.mkdir()
    for item in items:
        shutil.copyfile(REGISTRY.parent / item["file"], registry / item["file"])
    all_native = {i["name"] for i in items if i["native"]}
    for project in ("orders", "documents", "files", "shared"):
        example = ROOT / "examples" / project
        expected = tomllib.loads((example / "louvre.toml").read_text(encoding="utf-8"))
        direct = set(expected["dependencies"])
        native = set(expected.get("native-dependencies", {}))
        root = folder / project
        shutil.copytree(example / "src", root / "src")
        spec = ['entry="src/main.luau"', '[package]', 'name="Probe"', '[permissions]']
        spec.extend(f"{key}=true" for key, enabled in expected.get("permissions", {}).items() if enabled)
        for section in ("dependencies", "native-dependencies"):
            spec.append(f"[{section}]")
            for item in items:
                if item["native"] == (section == "native-dependencies"):
                    spec.append(f'{item["name"]} = {{ path = "../registry/{item["file"]}" }}')
        (root / "louvre.toml").write_text("\n".join(spec) + "\n", encoding="utf-8")
        command([cli, "sync", "--allow-native", "--offline"], root, env)
        binary = root / ("Probe" + SUFFIX)
        case = {"name": project}
        for mode in ("none", "auto"):
            flag = "--optimize=" + mode
            info = json.loads(command([cli, "analyze", "--json", flag], root, env))
            kept = {p["name"] for p in info["packages"] if p["retained"]}
            check(not info["fallbacks"], info["fallbacks"])
            check(kept == (direct | native if mode == "auto" else {i["name"] for i in items}), kept)
            check(set(info["native"]) == (native if mode == "auto" else all_native), info["native"])
            command([cli, "build", flag, "--force", "-o", binary], root, env)
            exe = binary / "Contents/MacOS/LouvreRuntime" if MAC else binary
            check("nodes" in command([exe, "--louvre-check"], folder, env), project)
            case[mode] = dict(bytes=disk_size(binary), packages=sorted(kept), workers=sorted(info["native"]),
                              worker_bytes=info["totals"]["worker_bytes_after"])
        print(f'{project:12} {case["none"]["bytes"]:>10,} -> {case["auto"]["bytes"]:>10,}'
              f'   {case["auto"]["workers"]}', flush=True)
        check(case["auto"]["bytes"] < case["none"]["bytes"], project)
        data.append(case)
        shutil.rmtree(root)
    return data


def measure(output):
    if not CLI:
        raise SystemExit("Set LOUVRE to a prebuilt desktop CLI")
    target = current_target()
    items = tomllib.loads(REGISTRY.read_text(encoding="utf-8"))["package"]
    check({i["name"] for i in items} == set(EXPORTS) | set(VIEWS), "expected the full registry")
    results = {"platform": target, "registry_sha256": digest(REGISTRY), "cli_sha256": digest(Path(CLI)), "cases": []}
    with tempfile.TemporaryDirectory(prefix="louvre-size-") as temp:
        folder = Path(temp).resolve()
        env = profile(folder)
        cli = folder / ("louvre.exe" if WINDOWS else "louvre")
        shutil.copy2(CLI, cli)
        for item in [None, *items]:
            name = item["name"] if item else ""
            root = folder / (name or "baseline")
            (root / "src").mkdir(parents=True)
            (root / "src/main.luau").write_text(probe(name), encoding="utf-8")
            (root / "louvre.toml").write_text('entry = "src/main.luau"\n[package]\nname = "Probe"\n', encoding="utf-8")
            binary = root / ("Probe" + SUFFIX)
            case = {"name": name or "baseline", "archive_bytes": 0, "worker_bytes": 0}
            if item:
                archive = REGISTRY.parent / item["file"]
                check(digest(archive) == item["sha256"], f"changed {name} archive")
                case["archive_bytes"] = archive.stat().st_size
                if item["native"]:
                    payload = json.loads(archive.read_bytes())["executables"][target]
                    case["worker_bytes"] = len(base64.b64decode(payload, validate=True))
                flags = ["--native"] if item["native"] else []
                command([cli, "add", name, *flags, "--registry", REGISTRY, "--offline"], root, env)
            else:
                command([cli, "sync", "--offline"], root, env)
            for mode in ("none", "auto"):
                flag = "--optimize=" + mode
                info = json.loads(command([cli, "analyze", "--json", flag], root, env))
                check(not info["fallbacks"], (name, info["fallbacks"]))
                check(info["totals"]["packages_after"] == int(bool(name)), name)
                check(info["totals"]["worker_bytes_after"] == case["worker_bytes"], name)
                if name == "icons" and mode == "auto":
                    check(info["totals"]["removed_functions"] == 38, "icons must retain only folder and search")
                if mode == "auto" and name in ("", "kit", "history", "jobs", "query", "testkit"):
                    check(info["output"]["template"] == "compact", f"{name} lost the compact runtime")
                command([cli, "build", flag, "--force", "-o", binary], root, env)
                program = binary / "Contents/MacOS/LouvreRuntime" if MAC else binary
                frame = json.loads(command([program, "--louvre-inspect"], folder, env))
                check(frame["nodes"], name)
                projection = [(n.get("id"), n.get("text"), n.get("kind")) for n in frame["nodes"]]
                if mode == "none":
                    full = projection
                else:
                    check(projection == full, f"{name} frame changed after pruning")
                case[mode] = {
                    "bytes": disk_size(binary),
                    "template": info["output"]["template"],
                    "bytecode": info["package_bytecode"].get(name, 0),
                    "removed_functions": info["totals"]["removed_functions"],
                }
            results["cases"].append(case)
            print(f'{case["name"]:12} {case["none"]["bytes"]:>10,} -> {case["auto"]["bytes"]:>10,}'
                  f'   {case["auto"]["template"]}', flush=True)
            shutil.rmtree(root)
        results["applications"] = applications(folder, cli, env, items)
    output.parent.mkdir(exist_ok=True, parents=True)
    output.write_text(json.dumps(results, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path, default=Path("target") / f"measure-{current_target()}.json")
    measure(parser.parse_args().out)

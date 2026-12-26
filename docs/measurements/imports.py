#!/usr/bin/env python3
"""Compare local and package imports with identical input code, without Rust."""
import argparse
import json
from pathlib import Path
import shutil
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from measure import disk_size
from verify import CLI, MAC, SUFFIX, WINDOWS, check, command, profile


def library(name):
    # Synthetic functions keep the cost of changing the import independent
    # of changes in the real icon collection. Both variants use two exports.
    lines = ['local ui=require("@sdk/ui")', "return {"]
    for i in range(32):
        key = ["folder", "search"][i] if i < 2 else f"mark{i}"
        if name == "icons":
            points = ",".join("{%d,%d}" % (2 + (x*5 + i*7) % 20, 2 + (x*i + 3*x*x + 7) % 20)
                              for x in range(6))
            node = ('ui.Canvas{label="%s",style={width=24,height=24},'
                    'ui.Path{points={%s},closed=false,stroke="#3355DD",stroke_width=2}}') % (key, points)
        else:
            node = 'ui.Text{"%s"}' % key.capitalize()
        lines.append(f"{key}=function() return {node} end,")
    return "\n".join([*lines, "}"])


def entry(module, call, lookup):
    lines = ['local ui=require("ui")', f'local icons=require("{module}")' if module else "",
             'local name=ui.state("folder")']
    if lookup:
        lines.append("local selected={folder=icons.folder,search=icons.search}")
    return "\n".join([*lines, "return ui.Row{" + call + "}", ""])


PAIR = "icons.folder(),icons.search()"
CASES = [
    ("static", "icons", PAIR),
    ("dynamic", "icons", "icons[name:get()](),icons.search()"),
    ("lookup", "icons", "selected[name:get()](),selected.search()"),
    ("text", "", 'ui.Text{"Folder"},ui.Text{"Search"}'),
    ("textpkg", "kit", PAIR),
    ("localmod", "./kit", PAIR),
    ("canvas", "", 'ui.Canvas{label="Folder",style={width=24,height=24}},'
                   'ui.Canvas{label="Search",style={width=24,height=24}}'),
]


def measure(tmp, source):
    env = profile(tmp)
    cli = tmp / ("louvre.exe" if WINDOWS else "louvre")
    shutil.copy2(source, cli)
    project = tmp / "app"
    (project / "src").mkdir(parents=True)
    (project / "louvre.toml").write_text('entry="src/main.luau"\n[package]\nname="IconProbe"\n', encoding="utf-8")

    def run(*args):
        return command([cli, *args], project, env)

    for name in ("icons", "kit"):
        pkg = project / name
        (pkg / "src").mkdir(parents=True)
        (pkg / "package.toml").write_text(f'name="{name}"\nversion="0.1.0"\nentry="src/main.luau"\n', encoding="utf-8")
        (pkg / "LICENSE").write_text("Local rendering fixture only.", encoding="utf-8")
        (pkg / "src/main.luau").write_text(library(name), encoding="utf-8")
        run("add", name, "--path", name, "--offline")
    shutil.copyfile(project / "kit/src/main.luau", project / "src/kit.luau")
    results = []
    frames = {}
    programs = {}
    for mode, module, call in CASES:
        (project / "src/main.luau").write_text(entry(module, call, mode == "lookup"), encoding="utf-8")
        run("check")
        info = json.loads(run("analyze", ".", "--json"))
        plan = json.loads(run("analyze", ".", "--optimize=size", "--json"))
        app = tmp / (mode + SUFFIX)
        run("build", ".", "-o", app)
        exe = app / "Contents/MacOS/LouvreRuntime" if MAC else app
        programs[mode] = exe
        frames[mode] = json.loads(command([exe, "--louvre-inspect"], tmp, env))["nodes"]
        path = {"kit": "packages/kit/", "./kit": "src/kit.luau"}.get(module, "packages/icons/")
        value = next(item for item in info["files"] if path in item["path"].replace("\\", "/"))
        results.append(dict(test=mode, size_plan=plan["renderers"], renderers=info["renderers"],
                            template=info["output"]["template"], removed=len(value["removed_functions"]),
                            bytecode=value["bytecode_after"], module_full=value["bytecode_before"],
                            total=disk_size(app), payload=info["output"]["payload_bytes"]))
    shutil.rmtree(project)
    cli.unlink()
    shutil.rmtree(env["LOUVRE_HOME"], ignore_errors=True)
    for name, exe in programs.items():
        fresh = dict(env, LOUVRE_HOME=str(tmp / ("empty-" + name)))
        nodes = json.loads(command([exe, "--louvre-inspect"], tmp, fresh))["nodes"]
        check(nodes and nodes == frames[name], f"{name} frame changed outside the project")
    check(frames["static"] == frames["dynamic"] == frames["lookup"], "icons rendered differently")
    check(frames["text"] == frames["textpkg"] == frames["localmod"], "text rendered differently")
    by_name = {r["test"]: r for r in results}
    for key in ("static", "lookup", "textpkg", "localmod"):
        check(by_name[key]["removed"] == 30, key)
    check(by_name["dynamic"]["removed"] == 0, "unsafe dynamic pruning")
    check(by_name["textpkg"]["bytecode"] == by_name["localmod"]["bytecode"], "different bytecode lengths")
    print("Package minus local:", by_name["textpkg"]["total"] - by_name["localmod"]["total"], "bytes")
    return results


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--cli", type=Path, default=CLI, required=not CLI)
    parser.add_argument("--out", type=Path, default=Path("target/imports.json"))
    parser.add_argument("--require-compact", action="store_true", help="fail if the package switches runtime")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="louvre-imports-") as directory:
        results = measure(Path(directory).resolve(), args.cli.resolve(strict=True))
    if args.require_compact:
        controls = [r for r in results if r["test"] in ("textpkg", "localmod")]
        check(all(r["template"] == "compact" for r in controls), "unexpected renderer in text cases")
        check(abs(controls[0]["total"] - controls[1]["total"]) < 16384, "large package overhead")
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(results, indent=2) + "\n", encoding="utf-8")

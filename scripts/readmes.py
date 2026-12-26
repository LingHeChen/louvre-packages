#!/usr/bin/env python3
"""Install each package offline and execute the exact Luau block from its README."""
import json
from pathlib import Path
import re
import tempfile
import tomllib

from docx import Document
from openpyxl import Workbook, load_workbook
from pptx import Presentation

from catalog import verify_catalog
from verify import CLI, REGISTRY, ROOT, check, command, profile


def expect(key, **fields):
    return dict(op="expect", id=key, timeout_ms=5000, **fields)


def press(key):
    return dict(op="press", id=key)


STEPS = {
    "kit": [press("sync"), expect("sync", checked=False)],
    "query": [expect("result", text="LOUVRE")],
    "statekit": [expect("total", text="合计 ¥0"), press("add"), press("add"),
                 expect("total", text="合计 ¥58"), press("clear"), expect("total", text="合计 ¥0")],
    "testkit": [expect("result", text="2 项通过")],
    "history": [press("undo"), expect("current", text="起点"),
                press("redo"), expect("current", text="第一段话")],
    "jobs": [expect("status", text="已完成")],
    "forms": [dict(op="input", id="name", text="仓库"), press("save"),
              expect("error", text="两次输入不一致"), dict(op="input", id="confirm", text="仓库"),
              expect("error", text="")],
    "treeview": [press("project.row.1"), expect("project.row.2"),
                 press("project.row.1"), expect("project.row.2", present=False)],
    "datagrid": [expect("orders.page", text="第 1 / 2 页  ·  3 行"), press("orders.next"),
                 expect("orders.page", text="第 2 / 2 页  ·  3 行")],
}


def native_source(name, example, folder):
    source, dest = folder / f"源 文件.{name}", folder / f"副本.{name}"
    variables = dict(inputPath=source, outputPath=dest)
    if name == "docx":
        doc = Document()
        doc.add_paragraph("上季度")
        doc.save(source)
    elif name == "pptx":
        deck = Presentation()
        slide = deck.slides.add_slide(deck.slide_layouts[1])
        slide.shapes.title.text = "上季度"
        deck.save(source)
    elif name == "xlsx":
        book = Workbook()
        for row in [["编码", "区域", "名称", "金额"], ["001", "华东", "甲", 1],
                    ["002", "西部", "乙", 2], ["001", "华北", "丙", 3]]:
            book.active.append(row)
        book.save(source)
    else:
        files = folder / "资料"
        files.mkdir()
        note = files / "原件.txt"
        note.write_text("需保留的文本", encoding="utf-8")
        variables = (dict(directory=files) if name == "filekit"
                     else dict(zipPath=folder / "资料.zip", filePath=note, newFolder=dest))
    before = source.read_bytes() if source.exists() else None

    def verify():
        if before is not None:
            check(source.read_bytes() == before, f"{name} changed the original")
        if name == "docx":
            check(Document(dest).paragraphs[0].text == "本季度", name)
        elif name == "pptx":
            check(Presentation(dest).slides[0].shapes.title.text == "本季度", name)
        elif name == "xlsx":
            check(list(load_workbook(dest).active.values)[1:] == [("001", "华东", "甲", 1),
                                                                  ("002", "西部", "乙", 2)], name)
        elif name == "archive":
            check((dest / "资料/说明.txt").read_bytes() == note.read_bytes(), name)

    # Native examples take caller-provided absolute paths and return a task.
    # Type checking also evaluates the initial frame. Start the verbatim
    # snippet only on press so a fast worker cannot write its output twice.
    prelude = "".join(f"local {key}={json.dumps(str(path), ensure_ascii=False)}\n"
                      for key, path in variables.items())
    runner = """
return work
end
local ui = require("ui")
local done = ui.state(false)
return ui.Column{
    ui.Button{id="start", text="Run", onClick=function()
        async(function() await(example()) done:set(true) end)
    end},
    ui.Text{id="done", text=ui.binding(function() return tostring(done:get()) end)},
}
"""
    return prelude + "local function example()\n" + example + runner, verify


def run(item, folder):
    name, native = item["name"], item["native"]
    path = ROOT / "extensions" / name / "package" if native else ROOT / "packages" / name
    samples = re.findall(r"```luau\n(.*?)\n```", (path / "README.md").read_text(encoding="utf-8"), re.S)
    check(len(samples) == 1, f"{name} must have one tested quick start")
    example = samples[0]
    project = folder / "demo"
    (project / "src").mkdir(parents=True)
    env = profile(folder)
    steps = STEPS.get(name, [])
    if native:
        example, verify = native_source(name, example, folder)
        steps = [expect("done", text="false"), press("start"), expect("done", text="true")]
    (project / "src/main.luau").write_text("--!strict\n" + example + "\n", encoding="utf-8")
    (project / "louvre.toml").write_text('entry="src/main.luau"\n[package]\nname="Demo"\n', encoding="utf-8")
    flags = ["--native"] if native else []
    command([CLI, "add", name, *flags, "--registry", REGISTRY, "--offline"], project, env)
    if env.get("LUAU_ANALYZE"):
        command([CLI, "check", "--types"], project, env)
    args = [CLI, "inspect", "--json"]
    if steps:
        (project / "steps.json").write_text(json.dumps(steps, ensure_ascii=False), encoding="utf-8")
        args.extend(["--replay", "steps.json"])
    nodes = json.loads(command(args, project, env))["nodes"]
    check(nodes, name)
    if name in ("icons", "charts"):
        check(sum(n["kind"] == "Canvas" for n in nodes) == (2 if name == "icons" else 1), (name, nodes))
    if native:
        verify()
    print(name, "README OK", flush=True)


if __name__ == "__main__":
    check(CLI, "Set LOUVRE to a prebuilt CLI")
    packages = tomllib.loads(REGISTRY.read_text(encoding="utf-8"))["package"]
    verify_catalog(packages)
    for item in packages:
        with tempfile.TemporaryDirectory(prefix="louvre-readme-") as home:
            run(item, Path(home).resolve())

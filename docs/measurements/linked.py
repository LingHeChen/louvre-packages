"""Exercise one real application in three modes after GitHub source installation."""
import json
from pathlib import Path
import shutil
import subprocess
from zipfile import ZipFile

import documents
import orders
from measure import disk_size
from pack import current_target, digest
from verify import CLI, MAC, SUFFIX, check, command, profile
from workers import Worker

NAMES = ["archive", "docx", "filekit", "pptx", "xlsx"]
SELECTED = [arg for name in NAMES for arg in ("--link-native", name)]
MODES = {"auto": ["--optimize=auto"], "size": ["--optimize=size"],
         "linked": ["--optimize=size", *SELECTED]}


class LinkedWorker(Worker):
    """Use the same dispatch point as the production worker transport."""

    def __init__(self, exe, name, env, root):
        self.seq = 0
        self.process = subprocess.Popen([exe, "--louvre-worker", name], cwd=root, env=env,
                                        stdin=subprocess.PIPE, stdout=subprocess.PIPE)


def rpc(exe, sample, env):
    # Hosted Macs can run the packaged executable and its workers without a Metal window.
    def worker(name):
        return LinkedWorker(exe, name, env, sample.parent)

    with worker("filekit") as w:
        scan = w.call("scan", path=sample)
        check(scan["files"] == 3 and w.call("close", id=scan["id"]), "file scan")
    with worker("docx") as w:
        doc = w.call("read", path=sample / "财务说明.docx")
        check(doc["total"] == 4 and doc["paragraphs"][2]["text"] == "去年预算", "paragraphs")
    with worker("pptx") as w:
        deck = w.call("read", path=sample / "演讲稿.pptx")
        slide = deck["slides"][0]
        check(deck["total"] == 2 and slide["hidden"] and slide["notes"] == ["关于去年预算"], "notes")
    with worker("xlsx") as w:
        book = w.call("open", path=sample / "年末订单.xlsx")
        options = dict(filter=dict(column=2, value="华东"), limit=10, totalColumn=4)
        page = w.call("page", id=book["id"], options=options)
        w.call("close", id=book["id"])
        check(page["total"] == 12500 and page["summary"] == 3437775000, "regional orders")
    with worker("archive") as w:
        paths = [{"path": p} for p in sorted(sample.iterdir())]
        output = sample / "资料.zip"
        w.call("create", path=output, files=paths)
        check(w.call("list", path=output)["total"] == 3, "archive members")
        w.call("extract", path=output, destination=sample / "恢复")


def exercise(app, fixtures, gui):
    root = app.parent
    env = profile(root)
    exe = app / "Contents/MacOS/LouvreRuntime" if MAC else app
    if MAC:
        command(["codesign", "--verify", "--strict", app], root, env)
    check("nodes" in command([exe, "--louvre-check"], root, env), app.name)
    check(json.loads(command([exe, "--louvre-inspect"], root, env))["nodes"], app.name)
    for mode in (["rpc"] if root.name == "linked" else []) + (["gui"] if gui else []):
        sample = root / mode
        shutil.copytree(fixtures, sample)
        if mode == "rpc":
            rpc(exe, sample, env)
        else:
            log = command([exe], root, dict(env, SAMPLES=str(sample)))
            check("PROBE ERROR" not in log and (sample / "恢复").is_dir(), log)
        with ZipFile(sample / "资料.zip") as result:
            check(sorted(result.namelist()) == sorted(p.name for p in fixtures.iterdir()), app)
            for original in fixtures.iterdir():
                restored = sample / "恢复" / original.name
                check(original.read_bytes() == result.read(original.name) == restored.read_bytes(), restored)


def build(work, dest, env):
    shutil.rmtree(work / "src")
    (work / "src").mkdir()
    shutil.copyfile(Path(__file__).with_suffix(".luau"), work / "src/main.luau")
    with (work / "louvre.toml").open("a", encoding="utf-8") as spec:
        spec.write('\n[env]\nallow = ["SAMPLES"]\n')
    command([CLI, "sync", "--locked", "--offline"], work, env)
    types = ["--types"] if env.get("LUAU_ANALYZE") else []
    command([CLI, "check", *types], work, env)
    for mode, flags in MODES.items():
        report = json.loads(command([CLI, "analyze", "--json", *flags], work, env))
        check(report["native"] == NAMES and not report["fallbacks"], report["native"])
        check(not report["in_process"] and report["linked_workers"] == (NAMES if mode == "linked" else []),
              report["linked_workers"])
        check((report["totals"]["worker_bytes_after"] == 0) == (mode == "linked"), mode)
        output = dest / mode / ("Probe" + SUFFIX)
        output.parent.mkdir(parents=True)
        subprocess.run([CLI, "build", *flags, "-o", output], cwd=work, env=env, check=True, timeout=3600)


def verify(dest, revision, output, gui):
    fixtures = dest / "fixtures"
    fixtures.mkdir()
    orders.fixture(fixtures / "年末订单.xlsx")
    documents.word(fixtures / "财务说明.docx")
    documents.slides(fixtures / "演讲稿.pptx")
    sizes = {}
    for mode in MODES:
        app = dest / mode / ("Probe" + SUFFIX)
        exercise(app, fixtures, gui)
        sizes[mode] = disk_size(app)
    data = dict(platform=current_target(), packages=revision, cli_sha256=digest(Path(CLI)),
                workers=NAMES, gui=gui, bytes=sizes)
    print("Five native packages · separate processes ·", data, flush=True)
    output.parent.mkdir(exist_ok=True, parents=True)
    output.write_bytes((json.dumps(data, indent=2) + "\n").encode())

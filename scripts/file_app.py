#!/usr/bin/env python3
"""Verify a real scan, directory navigation, ZIP and extraction through Luau."""
from pathlib import Path
import json
import os
import subprocess
import tempfile
from zipfile import ZipFile

from workers import ROOT


def check(project=ROOT / "examples/files", cli=os.environ.get("LOUVRE", "louvre"), env=None):
    with tempfile.TemporaryDirectory(prefix="louvre-files-") as tmp:
        folder = Path(tmp).resolve()
        source = folder / "年末资料"
        (source / "报告").mkdir(parents=True)
        text = source / "报告/华东.txt"
        text.write_bytes(b"1" * 4096)
        pending = folder / "取消本次扫描"
        pending.mkdir()
        for index in range(2000):
            (pending / str(index)).touch()
        archive = folder / "样本.zip"
        case = folder / "actions.json"
        steps = [
            dict(op="input", id="path", text=str(pending)),
            dict(op="press", id="scan"),
            dict(op="press", id="cancel"),
            dict(op="expect", id="status", text="操作已取消", timeout_ms=8000),
            dict(op="expect", id="metrics", text="尚未扫描"),
            dict(op="input", id="path", text=str(source)),
            dict(op="press", id="scan"),
            dict(op="expect", id="status", text="扫描完成 · 跳过 0 项及 0 个链接", timeout_ms=8000),
            dict(op="expect", id="metrics", text="4.0 KiB    1 个文件    1 个目录"),
            dict(op="expect", id="tree.row.2", present=True, timeout_ms=8000),
            dict(op="press", id="tree.row.2"),
            dict(op="expect", id="heading", text="报告"),
            dict(op="expect", id="entries.page", text="第 1 / 1 页  ·  1 行", timeout_ms=5000),
            dict(op="input", id="search", text="缺失"),
            dict(op="press", id="go"),
            dict(op="expect", id="entries.page", text="第 1 / 1 页  ·  0 行", timeout_ms=5000),
            dict(op="press", id="largest"),
            dict(op="expect", id="heading", text="全部文件"),
            dict(op="expect", id="entries.page", text="第 1 / 1 页  ·  1 行", timeout_ms=5000),
            dict(op="row", id="entries", index=1, key="n3"),
            dict(op="expect", id="selected", text="华东.txt"),
            dict(op="input", id="archive", text=str(archive)),
            dict(op="press", id="create"),
            dict(op="expect", id="status", text="已创建 ZIP · 1 个文件", timeout_ms=8000),
            dict(op="press", id="preview"),
            dict(op="expect", id="status", text="共 1 项 · 4.0 KiB · 华东.txt", timeout_ms=8000),
            dict(op="press", id="extract"),
            dict(op="expect", id="status", text="已解压 1 个文件至同名新目录", timeout_ms=8000),
            dict(op="expect", id="metrics", text="4.0 KiB    1 个文件    1 个目录"),
        ]
        case.write_text(json.dumps(steps, ensure_ascii=False), encoding="utf8")
        frame = json.loads(subprocess.check_output([cli, "inspect", "--json", "--replay", case],
                                                  cwd=project, env=env, timeout=65))
        with ZipFile(archive) as z:
            assert z.namelist() == ["华东.txt"] and z.read("华东.txt") == b"1" * 4096
        assert (folder / "样本 - 已解压/华东.txt").read_bytes() == text.read_bytes()
        assert not frame["pending_tasks"]
        print(f"File explorer · {len(steps)} actions · cancellation, retry, totals, tree, filtering, ZIP, extraction verified")


if __name__ == "__main__":
    check()

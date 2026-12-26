#!/usr/bin/env python3
"""Exercise the Luau review tool with real files in a temporary directory."""
from pathlib import Path
import json
import os
import subprocess
import tempfile

from docx import Document
from pptx import Presentation
from documents import FIND, TEXT, word, slides, preserved
from workers import ROOT


def check(project=ROOT / "examples/documents", cli=os.environ.get("LOUVRE", "louvre"), env=None):
    with tempfile.TemporaryDirectory(prefix="louvre-review-") as tmp:
        folder = Path(tmp).resolve()
        case = folder / "review.json"
        steps = []
        for ext, create, caption in (("docx", word, "Word   ·   4 段   ·   1 张表"),
                                     ("pptx", slides, "PowerPoint   ·   2 页")):
            path, output = folder / ("待校对." + ext), folder / ("已修订." + ext)
            create(path)
            steps += [
                dict(op="input", id="file", text=str(path)),
                dict(op="press", id="open"),
                dict(op="expect", id="status", text="已读取文档", timeout_ms=8000),
                dict(op="expect", id="caption", text=caption),
                dict(op="expect", id="line.1", present=True),
                dict(op="expect", id="notes", disabled=(ext == "docx")),
                dict(op="press", id="save"),
                dict(op="expect", id="status", text="请输入要查找的文字"),
                dict(op="input", id="find", text=FIND),
                dict(op="input", id="replacement", text=TEXT),
                dict(op="input", id="output", text=str(output)),
                dict(op="press", id="save"),
                dict(op="expect", id="status", text="副本已保存 · 替换 2 处", timeout_ms=8000),
            ]
        case.write_text(json.dumps(steps, ensure_ascii=False), encoding="utf-8")
        frame = json.loads(subprocess.check_output([cli, "inspect", "--replay", case, "--json"],
                                                 cwd=project, env=env, timeout=60))
        assert frame["pending_tasks"] == 0
        doc = Document(folder / "已修订.docx")
        assert doc.tables[0].cell(0, 0).text == TEXT
        deck = Presentation(folder / "已修订.pptx")
        assert all(page.placeholders[1].text == TEXT for page in deck.slides)
        assert all(page.notes_slide.notes_text_frame.text == "关于" + FIND for page in deck.slides)
        preserved(folder / "待校对.docx", folder / "已修订.docx", {"word/document.xml"})
        preserved(folder / "待校对.pptx", folder / "已修订.pptx", {"ppt/slides/slide1.xml", "ppt/slides/slide2.xml"})
        print(f"Document review · {len(steps)} actions · both independent copies verified")


if __name__ == "__main__":
    check()

#!/usr/bin/env python3
"""Create a real workbook outside Louvre and validate an event-driven export."""
from datetime import date
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
import tempfile
from time import monotonic

import openpyxl

ROOT = Path(__file__).resolve().parents[1]
CLI = os.environ.get("LOUVRE", "louvre")
DEMO = ROOT / "examples/orders"
HEADER = ("订单编号", "区域", "商品", "金额")


def order(i):
    key = (i - 1) % 49000 + 1
    area = ("华东", "华南", "华北", "西部")[key % 4]
    return (f"{key:08}", area, f"商品 {key%213:03}", i * 11)


def fixture(path):
    doc = openpyxl.Workbook(write_only=True)
    sheet = doc.create_sheet("十二月")
    sheet.append((*HEADER, "日期", "备注"))
    for i in range(1, 50001):
        sheet.append((*order(i), date(2026, 12, i % 28 + 1), None if i % 2 else "已复核"))
    doc.create_sheet("附表").append(["未导出的字段"])
    doc.save(path)


def expect(node, value, ms=0):
    return dict(op="expect", id=node, text=value, timeout_ms=ms)


def steps(source, dest, rows):
    return [
        expect("status", "示例已就绪", 8000),
        dict(op="input", id="file", text=str(source)),
        dict(op="press", id="open"),
        expect("status", "工作簿已打开", 14000),
        expect("sheet", "十二月"),
        expect("orders.page", "第 1 / 500 页  ·  50000 行"),
        expect("summary", f"合计   ¥ {sum(order(i)[3] for i in range(1,50001)):.2f}"),
        dict(op="press", id="orders.next"),
        expect("orders.page", "第 2 / 500 页  ·  50000 行", 5000),
        dict(op="row", id="orders", index=100, key="r201"),
        expect("selected", "00000200"),
        dict(op="press", id="preview"),
        expect("status", "全表 50000 行 · 1000 组重复 · 将移除 1000 行", 18000),
        expect("orders.page", "第 2 / 500 页  ·  50000 行"),
        dict(op="press", id="apply"),
        expect("status", "已移除 1000 行 · 源文件未改动", 12000),
        expect("orders.page", "第 2 / 490 页  ·  49000 行"),
        expect("summary", f"合计   ¥ {sum(order(i)[3] for i in range(1,49001)):.2f}"),
        dict(op="press", id="orders.next"),
        expect("orders.page", "第 3 / 490 页  ·  49000 行", 5000),
        dict(op="row", id="orders", index=1, key="r202"),
        expect("selected", "00000201"),
        dict(op="press", id="undo"),
        expect("status", "已撤销去重", 8000),
        expect("orders.page", "第 2 / 500 页  ·  50000 行"),
        expect("selected", "00000200"),
        expect("summary", f"合计   ¥ {sum(order(i)[3] for i in range(1,50001)):.2f}"),
        dict(op="press", id="redo"),
        expect("status", "已重做去重", 8000),
        expect("orders.page", "第 3 / 490 页  ·  49000 行"),
        expect("selected", "00000201"),
        dict(op="input", id="filter", text="华东"),
        dict(op="submit", id="filter"),
        expect("orders.page", "第 1 / 123 页  ·  12250 行", 10000),
        expect("summary", f"合计   ¥ {sum(r[3] for r in rows):.2f}"),
        dict(op="press", id="sort"),
        dict(op="expect", id="orders", disabled=False, timeout_ms=10000),
        dict(op="row", id="orders", index=1, key="r49001"),
        expect("selected", "00049000"),
        dict(op="input", id="output", text=str(dest)),
        dict(op="press", id="export"),
        expect("status", "已导出 12250 行", 18000),
    ]


def validate(project=DEMO, cli=CLI, env=None):
    with tempfile.TemporaryDirectory(prefix="louvre-orders-") as tmp:
        folder = Path(tmp).resolve()
        source = folder / "年末 订单.xlsx"
        dest = folder / "华东-已核对.xlsx"
        data = folder / "case.json"
        fixture(source)
        original = sha256(source.read_bytes()).digest()
        rows = [order(i) for i in range(49000, 0, -4)]
        case = steps(source, dest, rows)
        data.write_text(json.dumps(case, ensure_ascii=False), encoding="utf-8")
        start = monotonic()
        result = subprocess.run([cli, "inspect", "--replay", data, "--json"], cwd=project, env=env,
                                check=True, stdout=subprocess.PIPE, timeout=145)
        elapsed = monotonic() - start
        frame = json.loads(result.stdout)
        if frame["pending_tasks"] or sha256(source.read_bytes()).digest() != original:
            raise RuntimeError("leaked jobs or changed input workbook")
        doc = openpyxl.load_workbook(dest, read_only=True)
        try:
            actual = list(doc.active.values)
            if len(doc.sheetnames) != 1 or actual[:1] != [HEADER] or actual[1:] != rows:
                raise RuntimeError(f"unexpected export {len(actual)} rows, first two {actual[:2]}")
        finally:
            doc.close()
        print(f"XLSX · 50000 rows · 1000 duplicates · {len(rows)} exported · "
              f"sum {sum(r[3] for r in rows)} · {len(case)} actions in {elapsed:.2f}s · "
              f"frame {frame['memory_bytes']} bytes · {dest.stat().st_size} bytes on disk")


if __name__ == "__main__":
    validate()

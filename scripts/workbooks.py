"""Independent verification for real cell values, formulas and saved styles."""
from datetime import datetime
from pathlib import Path
import tempfile

import openpyxl
from workers import Worker


def test_xlsx(folder):
    src = folder / "原始.xlsx"
    new = folder / "新副本.xlsx"
    report = folder / "导出.xlsx"
    date = datetime(2024, 2, 29)
    book = openpyxl.Workbook()
    sheet = book.active
    sheet.title = "明细"
    sheet.append(["编号", "数量", "日期", "备注", "地址", "公式"])
    sheet.append(["00017", 17, date.date(), None, "上海|虹口", "=B2*3"])
    sheet.append(["00017", 9, date.date(), "含税", "北京|西城", "=B3*3"])
    book.create_sheet("隐藏的表").sheet_state = "hidden"
    book.save(src)
    with Worker("xlsx") as worker:
        meta = worker.call("open", path=src)
        assert meta["sheets"] == [{"name": "明细", "hidden": False}, {"name": "隐藏的表", "hidden": True}], meta
        key = meta["id"]
        page = worker.call("page", id=key, options={"limit": 1})
        row = page["rows"][0]["cells"]
        assert row == ["00017", "17", "2024-02-29", "", "上海|虹口", "51"], row
        worker.rejects("save", id=key, path=src)
        worker.rejects("page", id=key, options={"sheet": 0})
        worker.rejects("page", id=key, options={"unknown": True})
        for operation, args in [("split", {"firstColumn": 5, "delimiter": "|"}),
                                ("highlight", {"keys": [1]})]:
            preview = worker.call("preview", id=key, options=dict(operation=operation, **args))
            assert preview["affected"] == 2 and not preview["needsConfirmation"], preview
            worker.call("apply", id=key, token=preview["token"])
            worker.rejects("apply", id=key, token=preview["token"])
        worker.call("write", id=key, options={"row": 2, "column": 4, "values": [["=原文"]]})
        worker.call("save", id=key, path=new)
        worker.call("export", id=key, path=report)
        worker.call("close", id=key)
        worker.rejects("page", id=key)
    doc = openpyxl.load_workbook(new)
    a = doc.active
    assert a["A2"].value == "00017" and a["C2"].value == date
    assert a["F2"].value == "=B2*3" and a["F2"].data_type == "f"
    assert a["D2"].value == "=原文" and a["D2"].data_type == "s"
    assert a["G2"].value == "上海" and a["H3"].value == "西城"
    assert a["A2"].fill.fgColor.rgb.endswith("FFE19A") and a["B3"].fill.fgColor.rgb.endswith("FFE19A")
    doc.close()
    doc = openpyxl.load_workbook(report)
    a = doc.active
    assert a["C2"].value == "2024-02-29" and a["F2"].value == 51
    doc.close()
    print("XLSX · dates, hidden sheets, numeric IDs, blanks, literal text, formulas, splitting and highlights passed")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="louvre-workbooks-") as tmp:
        test_xlsx(Path(tmp).resolve())

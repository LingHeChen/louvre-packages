"""Drive real filesystem workers, including cancellation and staged publication."""
from pathlib import Path
import os
import stat
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from workers import Worker


def fixture(root):
    root.mkdir()
    (root / "报告").mkdir()
    (root / "报告" / "华东.txt").write_bytes(b"1" * 4096)
    (root / "报告" / "华南.txt").write_bytes(b"2" * 256)
    (root / "原始记录.csv").write_bytes(b"3" * 1800)
    (root / ".cache").write_bytes(b"skip")


def test_files(folder):
    root = folder / "项目资料"
    fixture(root)
    if os.name != "nt":
        (root / "报告" / "loop").symlink_to(root)
    with Worker("filekit") as worker:
        info = worker.call("scan", path=root)
        assert info["files"] == 3 and info["root"]["bytes"] == 6152 and not info["truncated"], info
        assert os.name == "nt" or info["links"] == 1
        page = worker.call("children", id=info["id"], key="n1", options={"directoriesOnly": True})
        assert page["total"] == 1 and page["entries"][0]["bytes"] == 4352
        top = worker.call("largest", id=info["id"], options={"limit": 1})
        assert top["total"] == 3 and top["entries"][0]["name"] == "华东.txt"
        assert worker.call("close", id=info["id"])
        worker.rejects("children", id=info["id"], key="n1")
        big = folder / "批量目录"
        big.mkdir()
        for i in range(4000):
            (big / f"row{i}").touch()
        # Cancel real pending directory jobs and follow up immediately.
        for _ in range(20):
            token = worker.rpc("start", {"op": "scan", "path": big})
            assert worker.rpc("cancel", token)
        final = worker.call("scan", path=big)
        assert final["files"] == 4000 and worker.call("close", id=final["id"])
        print("filekit · subtree totals, links, paging, 20 cancellations, 4000 entries and handle release passed")


def test_archive(folder):
    path = folder / "相册.zip"
    with ZipFile(path, "w", compression=ZIP_DEFLATED) as out:
        out.writestr("目录/", b"")
        out.writestr("目录/中文.txt", "青山绿水")
        out.writestr("omit.txt", b"x" * 512)
    with Worker("archive") as worker:
        listing = worker.call("list", path=path)
        assert listing["total"] == 3
        dest = folder / "已展开"
        result = worker.call("extract", path=path, destination=dest, names=["目录/中文.txt"])
        restored = dest / "目录/中文.txt"
        assert result["count"] == 1 and restored.read_text(encoding="utf-8") == "青山绿水"
        assert not (dest / "omit.txt").exists()
        worker.rejects("extract", path=path, destination=dest)
        copy = folder / "导出.zip"
        worker.call("create", path=copy, files=[{"path": restored, "name": "摘录/青山.txt"}])
        with ZipFile(copy) as check:
            assert check.read("摘录/青山.txt") == "青山绿水".encode()
        blocked = folder / "blocked"
        for bad_name in ("../outside", "folder/../../outside", "d:/file", "/absolute", "NUL.txt", "symlink"):
            with ZipFile(folder / "invalid.zip", "w") as out:
                item = ZipInfo(bad_name)
                if bad_name == "symlink":
                    item.create_system = 3
                    item.external_attr = (stat.S_IFLNK | 0o777) << 16
                out.writestr(item, b"../outside")
            worker.rejects("extract", path=folder / "invalid.zip", destination=blocked)
            assert not blocked.exists() and not (folder / "outside").exists()
        print("archive · ZIP round-trip, selection, no overwrite and rejected unsafe entries passed")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="louvre-files-") as temp:
        test_files(Path(temp).resolve())
        test_archive(Path(temp).resolve())

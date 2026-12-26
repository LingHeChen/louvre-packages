"""Round-trip Word and PowerPoint with independent Python parsers."""
from pathlib import Path
import tempfile
from zipfile import ZipFile

from docx import Document
from pptx import Presentation
from workers import Worker

FIND = "去年预算"
TEXT = "新计划 <A&B>"


def preserved(source, copy, changed):
    with ZipFile(source) as left, ZipFile(copy) as right:
        assert set(left.namelist()) == set(right.namelist())
        for name in left.namelist():
            assert (left.read(name) != right.read(name)) == (name in changed), name
        assert not right.testzip()


def word(path):
    original = Document()
    body = original.add_heading("", level=2)
    body.add_run("核对去年").bold = True
    body.add_run("预算与支出").italic = True
    original.add_paragraph("会上讨论了新方案。")
    table = original.add_table(rows=1, cols=2)
    table.cell(0, 0).text = FIND
    table.cell(0, 1).text = "¥1,500.00"
    original.sections[0].header.paragraphs[0].text = FIND
    original.save(path)


def test_word(folder):
    source = folder / "财务说明.docx"
    target = folder / "核对结果.docx"
    word(source)
    with Worker("docx") as worker:
        result = worker.call("read", path=source, options=dict(offset=1, limit=2))
        assert result["total"] == 4 and result["tables"] == 1, result
        assert result["paragraphs"][1]["inTable"] and result["paragraphs"][1]["text"] == FIND
        worker.rejects("replace", path=source, output=target, options=dict(find="not found", text="bad"))
        assert not target.exists()
        opts = dict(find=FIND, text=TEXT)
        result = worker.call("replace", path=source, output=target, options=opts)
        assert result == {"matches": 2, "parts": 1}
        worker.rejects("replace", path=source, output=target, options=opts)
    preserved(source, target, {"word/document.xml"})
    saved = Document(target)
    assert saved.paragraphs[0].text == "核对" + TEXT + "与支出"
    assert saved.paragraphs[0].runs[0].bold and saved.paragraphs[0].runs[1].italic
    assert saved.tables[0].cell(0, 0).text == TEXT
    assert saved.sections[0].header.paragraphs[0].text == FIND
    print("DOCX · split styled runs, Chinese, table cells, XML escaping and unchanged headers passed")


def slides(path):
    deck = Presentation()
    for i in range(2):
        page = deck.slides.add_slide(deck.slide_layouts[1])
        page.shapes.title.text = f"项目 {i + 1}"
        p = page.placeholders[1].text_frame.paragraphs[0]
        a = p.add_run()
        a.text = "去年"
        a.font.bold = True
        b = p.add_run()
        b.text = "预算"
        b.font.italic = True
        page.notes_slide.notes_text_frame.text = "关于" + FIND
        if i == 1:
            page._element.set("show", "0")
    # Order differs from the numbered XML filenames.
    ids = deck.slides._sldIdLst
    ids.insert(0, ids[-1])
    deck.save(path)


def test_slides(folder):
    source = folder / "演讲稿.pptx"
    target = folder / "副本.pptx"
    slides(source)
    with Worker("pptx") as worker:
        result = worker.call("read", path=source, options=dict(limit=1))
        first = result["slides"][0]
        assert result["total"] == 2 and first["title"] == "项目 2" and first["hidden"], result
        assert first["notes"] == ["关于" + FIND], first
        worker.rejects("replace", path=source, output=target, options=dict(find=FIND, text=TEXT, slide=0))
        result = worker.call("replace", path=source, output=target,
                             options=dict(find=FIND, text=TEXT, slide=1, includeNotes=True))
        assert result == {"matches": 2, "parts": 2}, result
    preserved(source, target, {"ppt/slides/slide2.xml", "ppt/notesSlides/notesSlide2.xml"})
    saved = Presentation(target)
    assert saved.slides[0].shapes.title.text == "项目 2"
    assert saved.slides[0].notes_slide.notes_text_frame.text == "关于" + TEXT
    assert saved.slides[0].placeholders[1].text == TEXT
    assert saved.slides[0].placeholders[1].text_frame.paragraphs[0].runs[0].font.bold
    assert saved.slides[1].placeholders[1].text == FIND
    print("PPTX · presentation order, hidden page, notes, selected slide, untouched media and layouts passed")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="louvre-documents-") as temp:
        test_word(Path(temp).resolve())
        test_slides(Path(temp).resolve())

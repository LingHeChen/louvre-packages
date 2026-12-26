//! The document body including paragraphs nested in table cells.
#![forbid(unsafe_code)]
use anyhow::{Result, ensure};
use louvre_ooxml::{Format, Package, Patch, WORD, Window, plain, tag};
use louvre_worker::Job;
use roxmltree::Document;
use serde_json::{Value, json};

const BODY: &str = "word/document.xml";
struct Word;
impl Format for Word {
    const EXT: &'static str = "docx";
    fn read(pkg: &mut Package, window: &Window, job: &Job) -> Result<Value> {
        let xml = pkg.xml(BODY)?;
        let doc = Document::parse(&xml)?;
        ensure!(
            tag(doc.root_element(), WORD, "document"),
            "not a Word document"
        );
        let count = |name: &str| doc.descendants().filter(|n| tag(*n, WORD, name)).count();
        let total = count("p");
        let range = window.range(total, 500)?;
        let mut paragraphs = Vec::with_capacity(range.len());
        let mut bytes = 0;
        for (i, p) in doc
            .descendants()
            .filter(|n| tag(*n, WORD, "p"))
            .enumerate()
            .skip(range.start)
            .take(range.len())
        {
            job.check()?;
            let style = p
                .descendants()
                .find(|n| tag(*n, WORD, "pStyle"))
                .and_then(|s| s.attribute((WORD, "val")));
            let text = plain(p, WORD);
            bytes += text.len();
            ensure!(bytes < 1024 * 1024, "request fewer paragraphs");
            let in_table = p.ancestors().any(|n| tag(n, WORD, "tc"));
            paragraphs.push(json!({"index":i+1,"style":style,"text":text,"inTable":in_table}));
        }
        Ok(json!({"total":total,"paragraphs":paragraphs,"tables":count("tbl")}))
    }
    fn edit(pkg: &mut Package, p: &Patch, job: &Job) -> Result<()> {
        ensure!(
            p.slide.is_none() && !p.include_notes,
            "slide options only apply to PPTX"
        );
        pkg.patch(BODY, WORD, p, job)
    }
}
pub fn serve() -> std::io::Result<()> {
    louvre_ooxml::serve::<Word>()
}

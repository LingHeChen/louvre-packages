//! Read slides in presentation order, resolve notes from internal relationships,
//! and change only DrawingML text. No master, media or animation rewriting.
#![forbid(unsafe_code)]
use anyhow::{Context, Result, ensure};
use louvre_ooxml::{DRAWING, Format, Package, Patch, REL, SLIDES, Window, plain, tag};
use louvre_worker::Job;
use roxmltree::{Document, Node};
use serde_json::{Value, json};
use std::collections::{HashMap, HashSet};

const MAIN: &str = "ppt/presentation.xml";
struct PowerPoint;

fn path(part: &str, target: &str) -> Result<String> {
    ensure!(
        !target.contains([':', '\\', '?', '#', '\0']),
        "invalid relationship"
    );
    let mut segments = if target.starts_with('/') {
        Vec::new()
    } else {
        part.rsplit_once('/')
            .context("missing part folder")?
            .0
            .split('/')
            .collect()
    };
    for s in target.split('/') {
        match s {
            "" | "." => {}
            ".." => {
                segments.pop().context("relationship leaves document")?;
            }
            _ => segments.push(s),
        }
    }
    Ok(segments.join("/"))
}
fn links(pkg: &mut Package, part: &str, kind: &str) -> Result<HashMap<String, String>> {
    let (parent, file) = part.rsplit_once('/').context("invalid slide path")?;
    let rels = format!("{parent}/_rels/{file}.rels");
    if !pkg.contains(&rels) {
        return Ok(HashMap::new());
    }
    let xml = pkg.xml(&rels)?;
    let doc = Document::parse(&xml)?;
    let mut links = HashMap::new();
    for rel in doc.root_element().children().filter(Node::is_element) {
        if rel.attribute("TargetMode") == Some("External")
            || rel.attribute("Type").and_then(|v| v.rsplit('/').next()) != Some(kind)
        {
            continue;
        }
        let id = rel.attribute("Id").context("no relationship id")?;
        let target = path(
            part,
            rel.attribute("Target").context("no relationship target")?,
        )?;
        ensure!(
            links.insert(id.into(), target).is_none(),
            "duplicate relationship id"
        );
    }
    Ok(links)
}
fn order(pkg: &mut Package) -> Result<Vec<String>> {
    let rels = links(pkg, MAIN, "slide")?;
    let xml = pkg.xml(MAIN)?;
    let doc = Document::parse(&xml)?;
    ensure!(
        tag(doc.root_element(), SLIDES, "presentation"),
        "invalid presentation"
    );
    let mut slides = Vec::new();
    let mut seen = HashSet::new();
    for node in doc
        .root_element()
        .children()
        .filter(|n| tag(*n, SLIDES, "sldIdLst"))
        .flat_map(|n| n.children())
        .filter(|n| tag(*n, SLIDES, "sldId"))
    {
        let id = node.attribute((REL, "id")).context("missing slide id")?;
        let slide = rels.get(id).context("missing internal slide target")?;
        ensure!(
            seen.insert(slide) && slides.len() < 10000,
            "invalid slide list"
        );
        slides.push(slide.clone());
    }
    Ok(slides)
}
fn notes(pkg: &mut Package, part: &str) -> Result<Option<String>> {
    let mut notes = links(pkg, part, "notesSlide")?;
    ensure!(notes.len() <= 1, "multiple notes targets");
    Ok(notes.drain().next().map(|(_, v)| v))
}
fn content(xml: &str, notes: bool) -> Result<(Vec<String>, String, bool)> {
    let doc = Document::parse(xml)?;
    let root = doc.root_element();
    ensure!(
        tag(root, SLIDES, if notes { "notes" } else { "sld" }),
        "invalid slide content"
    );
    let mut title = None;
    let mut lines = Vec::new();
    for shape in doc
        .descendants()
        .filter(|n| tag(*n, SLIDES, "sp") || tag(*n, SLIDES, "graphicFrame"))
    {
        let ty = shape
            .descendants()
            .find(|n| tag(*n, SLIDES, "ph"))
            .and_then(|n| n.attribute("type"));
        if matches!(ty, Some("sldImg" | "hdr" | "ftr" | "dt" | "sldNum")) {
            continue;
        }
        for p in shape.descendants().filter(|n| tag(*n, DRAWING, "p")) {
            let s = plain(p, DRAWING);
            if s.trim().is_empty() {
                continue;
            }
            if title.is_none() && matches!(ty, Some("title" | "ctrTitle")) {
                title = Some(s.clone());
            }
            lines.push(s);
        }
    }
    let first = title.or_else(|| lines.first().cloned()).unwrap_or_default();
    let hidden = matches!(root.attribute("show"), Some("0" | "false"));
    Ok((lines, first, hidden))
}

impl Format for PowerPoint {
    const EXT: &'static str = "pptx";
    fn read(pkg: &mut Package, window: &Window, job: &Job) -> Result<Value> {
        let order = order(pkg)?;
        let range = window.range(order.len(), 100)?;
        let mut slides = Vec::new();
        let mut bytes = 0;
        for i in range.clone() {
            job.check()?;
            let part = &order[i];
            let (lines, title, hidden) = content(&pkg.xml(part)?, false)?;
            let notes = match notes(pkg, part)? {
                Some(file) => content(&pkg.xml(&file)?, true)?.0,
                None => Vec::new(),
            };
            bytes += title.len() + lines.iter().chain(&notes).map(String::len).sum::<usize>();
            ensure!(bytes < 1024 * 1024, "request fewer slides");
            slides.push(
                json!({"index":i+1,"title":title,"paragraphs":lines,"notes":notes,"hidden":hidden}),
            );
            job.progress(10 + 80 * slides.len() / range.len());
        }
        Ok(json!({"total":order.len(),"slides":slides}))
    }
    fn edit(pkg: &mut Package, p: &Patch, job: &Job) -> Result<()> {
        let parts = order(pkg)?;
        if let Some(index) = p.slide {
            ensure!((1..=parts.len()).contains(&index), "unknown slide");
        }
        for (i, name) in parts.iter().enumerate() {
            if p.slide.is_some_and(|index| index != i + 1) {
                continue;
            }
            job.check()?;
            pkg.patch(name, DRAWING, p, job)?;
            if p.include_notes
                && let Some(target) = notes(pkg, name)?
            {
                pkg.patch(&target, DRAWING, p, job)?;
            }
            job.progress(10 + 55 * (i + 1) / parts.len());
        }
        Ok(())
    }
}

pub fn serve() -> std::io::Result<()> {
    louvre_ooxml::serve::<PowerPoint>()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn resolve_internal_relationships_only() {
        assert_eq!(
            path("ppt/slides/slide3.xml", "../notesSlides/notesSlide27.xml").unwrap(),
            "ppt/notesSlides/notesSlide27.xml"
        );
        assert_eq!(
            path(MAIN, "/ppt/slides/slide2.xml").unwrap(),
            "ppt/slides/slide2.xml"
        );
        assert!(path(MAIN, "../../secret").is_err());
        assert!(path(MAIN, "https://example.invalid/slide").is_err());
    }
}

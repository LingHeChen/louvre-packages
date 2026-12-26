//! Match within a paragraph even if Office split a word across differently
//! formatted runs. Insert in the first run and keep all unaffected suffixes.
use super::*;
use roxmltree::Node;
use std::ops::Range;

pub fn tag(n: Node<'_, '_>, ns: &str, name: &str) -> bool {
    n.has_tag_name((ns, name))
}
fn separator(n: Node<'_, '_>, ns: &str) -> Option<char> {
    if tag(n, ns, "tab") {
        Some('\t')
    } else if tag(n, ns, "br") || tag(n, ns, "cr") {
        Some('\n')
    } else {
        None
    }
}
pub fn plain(p: Node<'_, '_>, ns: &str) -> String {
    let mut result = String::new();
    for node in p.descendants().filter(Node::is_element) {
        if !tag(node, ns, "t") && separator(node, ns).is_none() {
            continue;
        }
        if node.ancestors().find(|n| tag(*n, ns, "p")) != Some(p) {
            continue;
        }
        if let Some(ch) = separator(node, ns) {
            result.push(ch)
        } else {
            result.push_str(node.text().unwrap_or(""))
        }
    }
    result
}

#[derive(Default)]
struct Runs {
    value: String,
    pieces: Vec<(Range<usize>, Range<usize>, Option<usize>)>,
}
#[derive(Default)]
struct Edits {
    items: Vec<(Range<usize>, String)>,
    count: usize,
    bytes: usize,
}
impl Edits {
    fn push(&mut self, range: Range<usize>, s: String) -> Result<()> {
        self.bytes += s.len();
        ensure!(
            self.items.len() < 300000 && self.bytes <= PART_LIMIT,
            "too much replacement text"
        );
        self.items.push((range, s));
        Ok(())
    }
}
impl Runs {
    fn flush(&mut self, patch: &Patch, edits: &mut Edits) -> Result<()> {
        if self.value.is_empty() {
            return Ok(());
        }
        let mut matches = self
            .value
            .match_indices(&patch.find)
            .map(|(i, s)| i..i + s.len())
            .peekable();
        for (local, xml, space) in self.pieces.drain(..) {
            let mut adjusted = String::new();
            let mut start = local.start;
            while let Some(found) = matches.peek() {
                if found.start >= local.end {
                    break;
                }
                if found.start >= local.start {
                    adjusted.push_str(&self.value[start..found.start]);
                    adjusted.push_str(&patch.text);
                    edits.count += 1;
                    ensure!(
                        edits.count <= 100_000 && adjusted.len() <= PART_LIMIT,
                        "too many changes"
                    );
                }
                start = local.end.min(found.end);
                if found.end > local.end {
                    break;
                }
                matches.next();
            }
            if start == local.start {
                continue;
            }
            adjusted.push_str(&self.value[start..local.end]);
            if let Some(index) = space
                && (adjusted.starts_with(' ') || adjusted.ends_with(' '))
            {
                edits.push(index..index, " xml:space=\"preserve\"".into())?;
            }
            let escaped = adjusted
                .replace('&', "&amp;")
                .replace('<', "&lt;")
                .replace('>', "&gt;");
            edits.push(xml, escaped)?;
        }
        self.value.clear();
        Ok(())
    }
}

pub fn replace(xml: &str, ns: &str, patch: &Patch, job: &Job) -> Result<(String, usize)> {
    ensure!(
        !xml.contains("<![CDATA["),
        "CDATA text editing is not supported"
    );
    let doc = Document::parse(xml)?;
    let mut runs = Runs::default();
    let mut edits = Edits::default();
    let mut group = None;
    for node in doc.descendants().filter(Node::is_element) {
        if tag(node, ns, "p")
            || separator(node, ns).is_some()
            || tag(node, ns, "fldChar")
            || tag(node, ns, "instrText")
            || tag(node, ns, "drawing")
            || tag(node, ns, "fld")
        {
            job.check()?;
            runs.flush(patch, &mut edits)?;
        } else if tag(node, ns, "t")
            && let Some(text) = node.first_child().filter(Node::is_text)
            && let Some(value) = text.text().filter(|s| !s.is_empty())
        {
            let next = node
                .ancestors()
                .find(|n| tag(*n, ns, "p") || tag(*n, ns, "fld"))
                .map(|n| n.id());
            if next != group {
                runs.flush(patch, &mut edits)?;
                group = next;
            }
            let span = text.range();
            let space = if ns == WORD && !node.attributes().any(|a| a.name() == "space") {
                Some(span.start - 1)
            } else {
                None
            };
            let first = runs.value.len();
            runs.value.push_str(value);
            runs.pieces.push((first..runs.value.len(), span, space));
        }
    }
    runs.flush(patch, &mut edits)?;
    if edits.count == 0 {
        return Ok((String::new(), 0));
    }
    let mut output = String::with_capacity(xml.len());
    let mut pos = 0;
    for (range, text) in edits.items {
        ensure!(range.start >= pos, "overlapping Office text");
        output.push_str(&xml[pos..range.start]);
        output.push_str(&text);
        pos = range.end;
    }
    output.push_str(&xml[pos..]);
    ensure!(output.len() <= PART_LIMIT, "modified XML exceeds 32 MiB");
    Ok((output, edits.count))
}
#[cfg(test)]
mod tests {
    use super::*;
    fn patch(find: &str, text: &str) -> Patch {
        Patch {
            find: find.into(),
            text: text.into(),
            slide: None,
            include_notes: false,
        }
    }
    #[test]
    fn keeps_suffix_escapes_entities_and_does_not_cross_breaks() -> Result<()> {
        let xml = format!(
            r#"<w:p xmlns:w="{WORD}"><w:r><w:t>前A</w:t></w:r><w:r><w:t>&amp;B后A&amp;B</w:t><w:tab/><w:t>A</w:t><w:br/><w:t>&amp;B</w:t></w:r></w:p>"#
        );
        let (copy, n) = replace(&xml, WORD, &patch("A&B", " &lt; "), &Job::default())?;
        assert_eq!(n, 2);
        let doc = Document::parse(&copy)?;
        assert_eq!(plain(doc.root_element(), WORD), "前 &lt; 后 &lt; \tA\n&B");
        assert!(copy.contains("xml:space=\"preserve\""));
        Ok(())
    }
    #[test]
    fn edits_multiple_adjacent_runs_and_empty_replacement() -> Result<()> {
        let xml = format!(r#"<p xmlns="{DRAWING}"><t>一</t><t>二三一</t><t>二</t><t>三四</t></p>"#);
        let (copy, n) = replace(&xml, DRAWING, &patch("一二三", ""), &Job::default())?;
        assert_eq!(n, 2);
        assert_eq!(plain(Document::parse(&copy)?.root_element(), DRAWING), "四");
        Ok(())
    }
}

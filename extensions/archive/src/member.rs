//! Archive member names stay relative and portable across the three OSes.
use anyhow::{Result, ensure};
use std::collections::HashMap;

#[derive(Default)]
pub struct Names {
    seen: HashMap<String, bool>,
}
impl Names {
    pub fn insert(&mut self, name: &str, directory: bool) -> Result<()> {
        ensure!(
            !name.is_empty()
                && name.len() <= 2048
                && !name.starts_with('/')
                && !name.contains(['\\', ':', '*', '?', '"', '<', '>', '|'])
                && !name.chars().any(char::is_control),
            "invalid ZIP path"
        );
        let leaf = if directory {
            name.strip_suffix('/').unwrap_or(name)
        } else {
            name
        };
        let mut path = String::new();
        let parts: Vec<_> = leaf.split('/').collect();
        ensure!(parts.len() <= 64, "ZIP directory nesting limit");
        for (i, part) in parts.iter().enumerate() {
            ensure!(
                !part.is_empty()
                    && *part != "."
                    && *part != ".."
                    && !part.ends_with([' ', '.'])
                    && part.len() <= 255,
                "invalid ZIP path component"
            );
            let dev = part
                .split('.')
                .next()
                .unwrap()
                .trim_end()
                .to_ascii_uppercase();
            ensure!(
                !matches!(
                    dev.as_str(),
                    "CON" | "PRN" | "AUX" | "NUL" | "CONIN$" | "CONOUT$"
                ) && !["COM", "LPT"]
                    .iter()
                    .any(|prefix| dev
                        .strip_prefix(prefix)
                        .is_some_and(|n| n.chars().count() == 1
                            && n.starts_with([
                                '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '¹', '²', '³'
                            ]))),
                "reserved ZIP name"
            );
            path.push('/');
            path.push_str(&part.to_lowercase());
            let folder = directory || i + 1 < parts.len();
            if let Some(previous) = self.seen.get(&path) {
                ensure!(folder && *previous, "ambiguous or duplicate ZIP entry");
            } else {
                ensure!(self.seen.len() < 50000, "too many nested ZIP paths");
                self.seen.insert(path.clone(), folder);
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rejects_unsafe_and_ambiguous_names() {
        for name in [
            "../root",
            "a/../../root",
            "/absolute",
            "a\\b",
            "C:/other",
            "a:stream",
            "a//b",
            "./a",
            "a../../b",
            "NUL",
            "con.txt",
            "dir/COM1.png",
            "a/space ",
            "evil.",
        ] {
            assert!(Names::default().insert(name, false).is_err(), "{name}");
        }
        let mut names = Names::default();
        names.insert("a/", true).unwrap();
        names.insert("a/示例.txt", false).unwrap();
        assert!(names.insert("A/示例.TXT", false).is_err());
        assert!(names.insert("a/示例.txt/more", false).is_err());
        assert!(names.insert("a", false).is_err());
    }
}

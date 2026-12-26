//! Portable spreadsheet slice of Qingban 0.6.11. See README.md for provenance.
#![forbid(unsafe_code)]
use anyhow::{Result, ensure};
use std::path::Path;
pub mod clean;
pub mod office;
mod text_file;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    Sheet,
    Csv,
}
impl Kind {
    pub fn from_path(path: &Path) -> Option<Self> {
        let ext = path.extension()?.to_str()?;
        if ext.eq_ignore_ascii_case("xlsx") {
            Some(Self::Sheet)
        } else if ext.eq_ignore_ascii_case("csv") {
            Some(Self::Csv)
        } else {
            None
        }
    }
}
fn read_document(path: &Path) -> Result<Vec<u8>> {
    use std::io::Read;
    const MAX_SIZE: u64 = 256 * 1024 * 1024;
    let file = std::fs::File::open(path)?;
    let len = file.metadata()?.len();
    ensure!(len <= MAX_SIZE, "文件超过 256 MiB，无法以轻量模式打开");
    let mut bytes = Vec::with_capacity(len as usize);
    file.take(MAX_SIZE + 1).read_to_end(&mut bytes)?;
    ensure!(
        bytes.len() <= MAX_SIZE as usize,
        "文件超过 256 MiB，无法以轻量模式打开"
    );
    Ok(bytes)
}

fn stage_file(
    path: &Path,
    allow_empty: bool,
    write: impl FnOnce(&mut std::fs::File) -> Result<()>,
) -> Result<tempfile::NamedTempFile> {
    let dir = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    let mut file = tempfile::NamedTempFile::new_in(dir)?;
    write(file.as_file_mut())?;
    ensure!(
        allow_empty || file.as_file().metadata()?.len() > 0,
        "文件写入失败"
    );
    if let Ok(meta) = path.metadata() {
        file.as_file().set_permissions(meta.permissions())?;
    }
    file.as_file().sync_all()?;
    Ok(file)
}

#[derive(Clone, Copy, PartialEq, Default, Debug)]
pub enum Align {
    #[default]
    Left,
    Center,
    Right,
}

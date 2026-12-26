//! Bounded Office container operations. Unchanged media and layout parts are
//! copied as-is, and no relationship can trigger external I/O.
#![forbid(unsafe_code)]
use anyhow::{Context, Result, ensure};
use louvre_worker::{Job, check_path};
use roxmltree::Document;
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    fs::File,
    io::{BufReader, Read, Write},
    path::{Path, PathBuf},
};
use zip::{ZipArchive, ZipWriter, write::SimpleFileOptions};
pub mod text;
pub use text::{plain, replace, tag};

const PART_LIMIT: usize = 32 << 20;
pub const WORD: &str = "http://schemas.openxmlformats.org/wordprocessingml/2006/main";
pub const DRAWING: &str = "http://schemas.openxmlformats.org/drawingml/2006/main";
pub const SLIDES: &str = "http://schemas.openxmlformats.org/presentationml/2006/main";
pub const REL: &str = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", deny_unknown_fields)]
pub enum Command {
    Read {
        path: PathBuf,
        #[serde(default)]
        options: Window,
    },
    Replace {
        path: PathBuf,
        output: PathBuf,
        options: Patch,
    },
}
#[derive(Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Window {
    #[serde(default)]
    pub offset: usize,
    pub limit: Option<usize>,
}
impl Window {
    pub fn range(&self, total: usize, max: usize) -> Result<std::ops::Range<usize>> {
        let limit = self.limit.unwrap_or(25.min(max));
        ensure!((1..=max).contains(&limit), "limit must be in 1..={max}");
        let begin = self.offset.min(total);
        Ok(begin..(begin + limit).min(total))
    }
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
pub struct Patch {
    pub find: String,
    pub text: String,
    pub slide: Option<usize>,
    #[serde(default)]
    pub include_notes: bool,
}

pub trait Format {
    const EXT: &'static str;
    fn read(pkg: &mut Package, window: &Window, job: &Job) -> Result<Value>;
    fn edit(pkg: &mut Package, patch: &Patch, job: &Job) -> Result<()>;
}

pub fn serve<F: Format>() -> std::io::Result<()> {
    louvre_worker::serve(|cmd: Command, job: &Job| {
        job.check()?;
        match cmd {
            Command::Read { path, options } => {
                let mut pkg = Package::open(&path, F::EXT, job)?;
                F::read(&mut pkg, &options, job)
            }
            Command::Replace {
                path,
                output,
                options,
            } => {
                check_path(&output, F::EXT, true)?;
                ensure!(
                    !options.find.is_empty()
                        && options.find.len() <= 65536
                        && options.text.len() <= 65536,
                    "expected a nonempty search string and at most 64 KiB of text"
                );
                ensure!(
                    !options.find.contains(['\t', '\n', '\r'])
                        && !options.text.contains(['\t', '\n', '\r']),
                    "replace within one continuous text run group"
                );
                let mut pkg = Package::open(&path, F::EXT, job)?;
                F::edit(&mut pkg, &options, job)?;
                ensure!(pkg.matches > 0, "no matching text");
                pkg.save(&output, job)?;
                Ok(json!({"matches":pkg.matches,"parts":pkg.changes.len()}))
            }
        }
    })
}

pub struct Package {
    zip: ZipArchive<BufReader<File>>,
    changes: HashMap<String, String>,
    matches: usize,
    written: usize,
    read: usize,
}
impl Package {
    fn open(path: &Path, ext: &str, job: &Job) -> Result<Self> {
        check_path(path, ext, false)?;
        let file = File::open(path)?;
        ensure!(file.metadata()?.len() <= 256 << 20, "file exceeds 256 MiB");
        let mut zip = ZipArchive::new(BufReader::new(file))?;
        ensure!(zip.len() <= 20000, "too many document parts");
        let mut size = 0;
        for i in 0..zip.len() {
            job.check()?;
            let part = zip.by_index_raw(i)?;
            ensure!(
                part.enclosed_name().is_some()
                    && !part.name().contains(['\\', '\0'])
                    && !part.encrypted()
                    && !part.is_symlink(),
                "invalid Office part"
            );
            ensure!(part.size() <= 256 << 20, "oversized Office part");
            size += part.size();
            ensure!(size <= 768 << 20, "Office container too large");
        }
        let mut pkg = Self {
            zip,
            changes: HashMap::new(),
            matches: 0,
            written: 0,
            read: 0,
        };
        let types = pkg.xml("[Content_Types].xml")?;
        Document::parse(&types)?;
        job.progress(5);
        Ok(pkg)
    }
    pub fn contains(&self, name: &str) -> bool {
        self.zip.index_for_name(name).is_some()
    }
    pub fn xml(&mut self, name: &str) -> Result<String> {
        let file = self
            .zip
            .by_name(name)
            .with_context(|| format!("missing XML {name}"))?;
        ensure!(file.size() <= PART_LIMIT as u64, "XML part exceeds 32 MiB");
        let mut body = String::new();
        file.take(PART_LIMIT as u64 + 1).read_to_string(&mut body)?;
        self.read += body.len();
        ensure!(
            body.len() <= PART_LIMIT && self.read <= 256 << 20,
            "XML read budget exceeded"
        );
        Ok(body)
    }
    pub fn patch(&mut self, name: &str, ns: &str, p: &Patch, job: &Job) -> Result<()> {
        job.check()?;
        ensure!(!self.changes.contains_key(name), "duplicate part reference");
        let original = self.xml(name)?;
        let (next, count) = replace(&original, ns, p, job)?;
        if count > 0 {
            self.written += next.len();
            self.matches += count;
            ensure!(
                self.written <= 96 << 20 && self.matches <= 100_000,
                "too many changes"
            );
            Document::parse(&next)?;
            self.changes.insert(name.to_owned(), next);
        }
        Ok(())
    }
    fn save(&mut self, path: &Path, job: &Job) -> Result<()> {
        let mut temp =
            tempfile::NamedTempFile::new_in(path.parent().context("invalid output path")?)?;
        {
            let mut writer = ZipWriter::new(temp.as_file_mut());
            for i in 0..self.zip.len() {
                job.check()?;
                job.progress(70 + i * 28 / self.zip.len());
                let part = self.zip.by_index_raw(i)?;
                if let Some(data) = self.changes.get(part.name()) {
                    writer.start_file(part.name(), SimpleFileOptions::default())?;
                    writer.write_all(data.as_bytes())?;
                } else {
                    writer.raw_copy_file(part)?;
                }
            }
            writer.finish()?;
        }
        temp.as_file().sync_all()?;
        job.check()?;
        temp.persist_noclobber(path)?;
        Ok(())
    }
}

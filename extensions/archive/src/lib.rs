#![forbid(unsafe_code)]
mod member;
use anyhow::{Context, Result, ensure};
use louvre_worker::{Job, check_path};
use member::Names;
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    collections::HashSet,
    fs::{self, File},
    io::{BufReader, Read, Write},
    path::{Path, PathBuf},
};
use zip::{ZipArchive, ZipWriter, write::SimpleFileOptions};

const MAX_FILES: usize = 10000;
const ARCHIVE_LIMIT: u64 = 512 << 20;
const MEMBER_LIMIT: u64 = 256 << 20;
#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", deny_unknown_fields)]
enum Command {
    Create {
        path: PathBuf,
        files: Vec<Input>,
    },
    List {
        path: PathBuf,
        #[serde(default)]
        options: Page,
    },
    Extract {
        path: PathBuf,
        destination: PathBuf,
        names: Option<Vec<String>>,
    },
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Input {
    path: PathBuf,
    name: Option<String>,
}
#[derive(Default, Deserialize)]
#[serde(deny_unknown_fields)]
struct Page {
    #[serde(default)]
    offset: usize,
    limit: Option<usize>,
}

fn copy(input: &mut impl Read, out: &mut impl Write, size: u64, job: &Job) -> Result<()> {
    let mut buf = [0u8; 65536];
    let mut n = 0;
    loop {
        job.check()?;
        let got = input.read(&mut buf)?;
        if got == 0 {
            break;
        }
        n += got as u64;
        ensure!(n <= size, "unexpected data past declared size");
        out.write_all(&buf[..got])?;
    }
    ensure!(n == size, "entry length mismatch");
    Ok(())
}
fn create(path: &Path, files: Vec<Input>, job: &Job) -> Result<Value> {
    check_path(path, "zip", true)?;
    let count = files.len();
    ensure!(
        (1..=MAX_FILES).contains(&count),
        "expected 1 to 10000 files"
    );
    let mut names = Names::default();
    let mut tmp =
        tempfile::NamedTempFile::new_in(path.parent().context("missing output directory")?)?;
    let mut bytes = 0;
    {
        let mut out = ZipWriter::new(tmp.as_file_mut());
        for (i, item) in files.into_iter().enumerate() {
            job.check()?;
            ensure!(
                item.path.is_absolute() && item.path.symlink_metadata()?.is_file(),
                "provide absolute regular file paths"
            );
            let mut input = File::open(&item.path)?;
            let size = input.metadata()?.len();
            ensure!(size <= MEMBER_LIMIT, "ZIP entry exceeds 256 MiB");
            bytes += size;
            ensure!(bytes <= ARCHIVE_LIMIT, "input exceeds 512 MiB");
            let name = item
                .name
                .as_deref()
                .or_else(|| item.path.file_name()?.to_str())
                .context("invalid file name")?;
            names.insert(name, false)?;
            out.start_file(name, SimpleFileOptions::default().unix_permissions(0o644))?;
            copy(&mut input, &mut out, size, job)?;
            job.progress((i + 1) * 98 / count);
        }
        out.finish()?;
    }
    ensure!(
        tmp.as_file().metadata()?.len() <= ARCHIVE_LIMIT,
        "ZIP file exceeds 512 MiB"
    );
    tmp.as_file().sync_all()?;
    job.check()?;
    tmp.persist_noclobber(path)?;
    Ok(json!({"count":count,"bytes":bytes}))
}

struct Archive {
    zip: ZipArchive<BufReader<File>>,
    bytes: u64,
}
impl Archive {
    fn open(path: &Path, job: &Job) -> Result<Self> {
        check_path(path, "zip", false)?;
        let file = File::open(path)?;
        ensure!(
            file.metadata()?.len() <= ARCHIVE_LIMIT,
            "ZIP file exceeds 512 MiB"
        );
        let mut zip = ZipArchive::new(BufReader::new(file))?;
        ensure!(zip.len() <= MAX_FILES, "too many ZIP members");
        let mut names = Names::default();
        let mut bytes = 0;
        for i in 0..zip.len() {
            job.check()?;
            let member = zip.by_index_raw(i)?;
            ensure!(
                !member.encrypted() && !member.is_symlink() && member.enclosed_name().is_some(),
                "unsupported ZIP entry"
            );
            let kind = member.unix_mode().unwrap_or_default() & 0o170000;
            ensure!(matches!(kind, 0 | 0o040000 | 0o100000), "special ZIP entry");
            names.insert(member.name(), member.is_dir())?;
            ensure!(member.size() <= MEMBER_LIMIT, "ZIP entry exceeds 256 MiB");
            bytes += member.size();
            ensure!(bytes <= ARCHIVE_LIMIT, "uncompressed data exceeds 512 MiB");
        }
        job.progress(10);
        Ok(Self { zip, bytes })
    }
    fn list(&mut self, options: Page, job: &Job) -> Result<Value> {
        let limit = options.limit.unwrap_or(100);
        ensure!((1..=500).contains(&limit), "limit must be in 1..=500");
        let mut entries = Vec::new();
        let begin = options.offset.min(self.zip.len());
        for i in begin..(begin + limit).min(self.zip.len()) {
            job.check()?;
            let part = self.zip.by_index_raw(i)?;
            entries.push(
                json!({"name":part.name(),"bytes":part.size(),"directory":part.is_dir(),
                "compressed":part.compressed_size()}),
            );
        }
        Ok(json!({"total":self.zip.len(),"bytes":self.bytes,"entries":entries}))
    }

    fn extract(&mut self, dir: &Path, picks: Option<Vec<String>>, job: &Job) -> Result<Value> {
        ensure!(
            dir.is_absolute() && !dir.try_exists()?,
            "choose a new absolute directory path"
        );
        let mut selected = picks.map(|names| names.into_iter().collect::<HashSet<_>>());
        ensure!(
            selected.as_ref().is_none_or(|set| !set.is_empty()),
            "no entries selected"
        );
        let parent = dir.parent().context("missing destination parent")?;
        let stage = tempfile::Builder::new()
            .prefix(".louvre-")
            .tempdir_in(parent)?;
        let len = self.zip.len();
        let mut bytes = 0;
        let mut count = 0;
        for i in 0..len {
            job.check()?;
            job.progress(10 + 88 * i / len);
            let mut member = self.zip.by_index(i)?;
            if let Some(set) = selected.as_mut()
                && !set.remove(member.name())
            {
                continue;
            }
            let path = stage.path().join(member.name());
            if member.is_dir() {
                fs::create_dir_all(path)?;
                continue;
            }
            fs::create_dir_all(path.parent().context("missing file parent")?)?;
            let mut out = File::create_new(path)?;
            let size = member.size();
            copy(&mut member, &mut out, size, job)?;
            bytes += size;
            count += 1;
        }
        ensure!(selected.is_none_or(|s| s.is_empty()), "unknown ZIP entry");
        job.check()?;
        publish(stage.path(), dir)?;
        Ok(json!({"count":count,"bytes":bytes}))
    }
}
#[cfg(unix)]
fn publish(stage: &Path, dir: &Path) -> Result<()> {
    use rustix::fs::{CWD, RenameFlags, renameat_with};
    renameat_with(CWD, stage, CWD, dir, RenameFlags::NOREPLACE)?;
    Ok(())
}
#[cfg(windows)]
fn publish(stage: &Path, dir: &Path) -> Result<()> {
    // MoveFileEx cannot replace a destination directory on Windows.
    ensure!(!dir.try_exists()?, "destination already exists");
    fs::rename(stage, dir)?;
    Ok(())
}
pub fn serve() -> std::io::Result<()> {
    louvre_worker::serve(move |command: Command, job| match command {
        Command::Create { path, files } => create(&path, files, job),
        Command::List { path, options } => Archive::open(&path, job)?.list(options, job),
        Command::Extract {
            path,
            destination,
            names,
        } => Archive::open(&path, job)?.extract(&destination, names, job),
    })
}
#[cfg(test)]
mod tests;

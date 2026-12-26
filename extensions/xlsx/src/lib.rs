//! Stateful XLSX worker. A handle is local to the caller's worker process.
#![forbid(unsafe_code)]
mod clean;
mod view;
use anyhow::{Context, Result, ensure};
use louvre_worker::{Job, check_path};
use qingban_sheet::office::sheet::{Book, COLS, LoadProgress, ROWS, Sheet};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    path::{Path, PathBuf},
};

fn one() -> usize {
    1
}
fn yes() -> bool {
    true
}
fn index(value: usize, limit: usize) -> Result<usize> {
    ensure!(
        (1..=limit).contains(&value),
        "index {value} must be in 1..={limit}"
    );
    Ok(value - 1)
}

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", deny_unknown_fields)]
enum Command {
    Open {
        path: PathBuf,
    },
    Create,
    Page {
        id: u64,
        #[serde(default)]
        options: view::Page,
    },
    Write {
        id: u64,
        options: Write,
    },
    Preview {
        id: u64,
        options: clean::Options,
    },
    Apply {
        id: u64,
        token: u64,
        #[serde(default)]
        confirm: bool,
    },
    Discard {
        id: u64,
        token: u64,
    },
    Save {
        id: u64,
        path: PathBuf,
    },
    Export {
        id: u64,
        path: PathBuf,
        #[serde(default)]
        options: view::View,
    },
    Snapshot {
        id: u64,
    },
    Restore {
        id: u64,
        version: u64,
    },
    Forget {
        id: u64,
        version: u64,
    },
    Close {
        id: u64,
    },
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Write {
    #[serde(default = "one")]
    sheet: usize,
    #[serde(default = "one")]
    row: usize,
    #[serde(default = "one")]
    column: usize,
    values: Vec<Vec<Value>>,
}

#[derive(Default)]
struct Session {
    serial: u64,
    books: HashMap<u64, Document>,
}
struct Document {
    book: Book,
    view: Option<view::Cached>,
    preview: Option<clean::Pending>,
    revision: u64,
    versions: HashMap<u64, Book>,
}
fn blank(job: &Job) -> Result<Book> {
    Book::read_bytes(
        include_bytes!("../../../vendor/qingban-sheet/assets/blank.xlsx").to_vec(),
        &LoadProgress::with_cancel(job.stop.clone()),
    )
}
fn persist(book: &Book, path: &Path, job: &Job) -> Result<()> {
    check_path(
        path,
        if book.kind() == qingban_sheet::Kind::Csv {
            "csv"
        } else {
            "xlsx"
        },
        true,
    )?;
    job.check()?;
    let file = book.stage(path)?;
    job.check()?;
    file.persist_noclobber(path)?;
    Ok(())
}
impl Document {
    fn ready(&self, sheet: usize, job: &Job) -> Result<&Sheet> {
        let data = &self.book.sheets[index(sheet, self.book.sheets.len())?];
        data.finish_index(&job.stop)?;
        job.check()?;
        Ok(data)
    }
    fn commit(&mut self, book: Book, job: &Job) -> Result<Value> {
        job.check()?;
        self.revision += 1;
        self.book = book;
        self.view = None;
        self.preview = None;
        Ok(json!({"revision":self.revision}))
    }
    fn write(&mut self, options: Write, job: &Job) -> Result<Value> {
        let Write {
            sheet,
            row,
            column,
            values,
        } = options;
        let start = index(row, ROWS)?;
        let first = index(column, COLS)?;
        let width = values.first().context("missing rows")?.len();
        ensure!(
            !values.is_empty()
                && width > 0
                && start + values.len() <= ROWS
                && first + width <= COLS
                && width * values.len() <= 100_000,
            "invalid cell range"
        );
        self.ready(sheet, job)?;
        let mut book = self.book.clone();
        let data = &mut book.sheets[sheet - 1];
        data.prepare(start..start + values.len(), &job.stop)?;
        for (i, values) in values.into_iter().enumerate() {
            job.check()?;
            ensure!(
                values.len() == width,
                "all rows must have the same number of columns"
            );
            for (j, value) in values.into_iter().enumerate() {
                let at = (start + i, first + j);
                match value {
                    Value::String(s) => {
                        ensure!(
                            s.encode_utf16().count() <= 32767
                                && s.chars().all(|c| matches!(c, '\n' | '\r' | '\t')
                                    || (c >= ' ' && !matches!(c, '\u{fffe}' | '\u{ffff}'))),
                            "invalid Excel text"
                        );
                        data.write_value(at, s, true)?;
                    }
                    Value::Number(n) => data.write_value(at, n.to_string(), false)?,
                    _ => anyhow::bail!("only strings and numbers are supported"),
                }
            }
        }
        self.commit(book, job)
    }
}
impl Session {
    fn new_document(&mut self, path: Option<&Path>, job: &Job) -> Result<Value> {
        ensure!(self.books.len() < 8, "close an existing workbook first");
        job.progress(5);
        let book = match path {
            Some(path) => {
                check_path(
                    path,
                    if qingban_sheet::Kind::from_path(path) == Some(qingban_sheet::Kind::Csv) {
                        "csv"
                    } else {
                        "xlsx"
                    },
                    false,
                )?;
                Book::open(path, &LoadProgress::with_cancel(job.stop.clone()))?
            }
            None => blank(job)?,
        };
        ensure!(
            !book.sheets.is_empty() && book.sheets.len() <= 1024,
            "unsupported sheet count"
        );
        job.check()?;
        self.serial += 1;
        let id = self.serial;
        let sheets: Vec<_> = book
            .sheets
            .iter()
            .map(|s| json!({"name":s.name,"hidden":s.hidden}))
            .collect();
        let meta = json!({"id":id,"active":book.active+1,"sheets":sheets});
        self.books.insert(
            id,
            Document {
                book,
                view: None,
                preview: None,
                revision: 0,
                versions: HashMap::new(),
            },
        );
        Ok(meta)
    }
    fn book(&mut self, id: u64) -> Result<&mut Document> {
        self.books.get_mut(&id).context("workbook is closed")
    }
    fn run(&mut self, command: Command, job: &Job) -> Result<Value> {
        job.check()?;
        match command {
            Command::Open { path } => self.new_document(Some(&path), job),
            Command::Create => self.new_document(None, job),
            Command::Page { id, options } => self.book(id)?.page(options, job),
            Command::Write { id, options } => self.book(id)?.write(options, job),
            Command::Preview { id, options } => {
                self.serial += 1;
                let token = self.serial;
                self.book(id)?.preview(options, token, job)
            }
            Command::Apply { id, token, confirm } => self.book(id)?.apply(token, confirm, job),
            Command::Discard { id, token } => {
                let doc = self.book(id)?;
                doc.pending(token)?;
                doc.preview = None;
                Ok(json!(true))
            }
            Command::Save { id, path } => {
                persist(&self.book(id)?.book, &path, job)?;
                Ok(json!(true))
            }
            Command::Export { id, path, options } => self.book(id)?.export(&path, options, job),
            Command::Snapshot { id } => {
                self.serial += 1;
                let version = self.serial;
                let doc = self.book(id)?;
                ensure!(
                    doc.versions.len() < 8,
                    "workbook version limit reached, release an older snapshot"
                );
                let snapshot = doc.book.clone();
                job.check()?;
                doc.versions.insert(version, snapshot);
                Ok(json!(version))
            }
            Command::Restore { id, version } => {
                let doc = self.book(id)?;
                let prior = doc
                    .versions
                    .get(&version)
                    .context("expired workbook version")?
                    .clone();
                doc.commit(prior, job)
            }
            Command::Forget { id, version } => {
                Ok(json!(self.book(id)?.versions.remove(&version).is_some()))
            }
            Command::Close { id } => Ok(json!(self.books.remove(&id).is_some())),
        }
    }
}

pub fn serve() -> std::io::Result<()> {
    let mut session = Session::default();
    louvre_worker::serve(move |command, job| session.run(command, job))
}
#[cfg(test)]
mod tests;

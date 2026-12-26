use super::*;
use qingban_sheet::clean::{Delimiter, Operation, Preview, Request, Split};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Options {
    operation: Kind,
    #[serde(default = "one")]
    sheet: usize,
    #[serde(default = "one")]
    first_column: usize,
    last_column: Option<usize>,
    keys: Option<Vec<usize>>,
    #[serde(default = "yes")]
    header: bool,
    #[serde(default = "yes")]
    trim: bool,
    #[serde(default)]
    ignore_case: bool,
    #[serde(default)]
    keep_last: bool,
    #[serde(default = "yes")]
    by_row: bool,
    #[serde(default = "yes")]
    append: bool,
    #[serde(default = "yes")]
    quotes: bool,
    #[serde(default)]
    merge: bool,
    delimiter: Option<String>,
}
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
enum Kind {
    Deduplicate,
    Split,
    Highlight,
}

pub struct Pending {
    token: u64,
    sheet: usize,
    highlight: bool,
    preview: Preview,
}

impl Document {
    pub fn preview(&mut self, o: Options, token: u64, job: &Job) -> Result<Value> {
        let sheet = self.ready(o.sheet, job)?;
        let (end, max_col) = sheet.view_extent();
        let first = index(o.first_column, COLS)?;
        let last = match o.last_column {
            Some(col) => index(col, COLS)?,
            None if matches!(o.operation, Kind::Split) => first,
            None => max_col,
        };
        let keys = o
            .keys
            .unwrap_or_else(|| vec![first + 1])
            .into_iter()
            .map(|col| index(col, COLS))
            .collect::<Result<Vec<_>>>()?;
        let operation = match o.operation {
            Kind::Deduplicate => Operation::Deduplicate {
                keep_last: o.keep_last,
            },
            Kind::Highlight => {
                ensure!(!sheet.is_csv(), "CSV cannot store cell styles");
                ensure!(!sheet.readonly(), "protected sheet");
                Operation::Highlight { by_row: o.by_row }
            }
            Kind::Split => Operation::Split(Split {
                delimiter: match o.delimiter {
                    None => Delimiter::Comma,
                    Some(value) => Delimiter::Custom(value),
                },
                quotes: o.quotes,
                merge: o.merge,
                append: o.append,
            }),
        };
        let req = Request {
            sheet: o.sheet - 1,
            from: (0, first),
            to: (end, last),
            through_end: true,
            header: o.header,
            keys,
            trim: o.trim,
            ignore_case: o.ignore_case,
            visible: None,
            operation,
        };
        job.progress(20);
        let p = req.prepare(self.book.clone(), &job.stop)?;
        let examples: Vec<_> = p
            .examples
            .iter()
            .map(|e| {
                json!({"row":e.at.0+1, "column":e.at.1+1,
            "matchRow":e.matches.map(|at|at.0+1),"fields":e.fields})
            })
            .collect();
        let result = json!({"token":token, "rows":p.rows, "affected":p.affected,
            "groups":p.groups,"skippedBlank":p.skipped_blank,"conflicts":p.conflicts,
            "formulas":p.formulas,"needsConfirmation":p.needs_confirmation(),"examples":examples,
            "firstColumn":p.target.0+1,"lastColumn":p.target.1+1,"revision":self.revision});
        job.check()?;
        self.preview = Some(Pending {
            token,
            sheet: req.sheet,
            highlight: matches!(o.operation, Kind::Highlight),
            preview: p,
        });
        Ok(result)
    }

    pub fn pending(&self, token: u64) -> Result<&Pending> {
        self.preview
            .as_ref()
            .filter(|p| p.token == token)
            .context("expired preview")
    }

    pub fn apply(&mut self, token: u64, confirm: bool, job: &Job) -> Result<Value> {
        let pending = self.pending(token)?;
        let p = &pending.preview;
        ensure!(
            confirm || !p.needs_confirmation(),
            "preview requires explicit confirmation"
        );
        if p.affected == 0 {
            self.preview = None;
            return Ok(json!({"revision":self.revision}));
        }
        let book = if pending.highlight {
            let (first, last) = p.target;
            ensure!(
                (p.last_row - p.first_row + 1) * (last - first + 1) <= 2_000_000,
                "highlight limited to 2 million cells"
            );
            let mut book = self.book.clone();
            let sheet = &mut book.sheets[pending.sheet];
            for r in p.first_row..=p.last_row {
                job.check()?;
                for c in first..=last {
                    let at = (r, c);
                    if p.marks.contains(at) {
                        ensure!(!sheet.locked(at), "cannot highlight locked cells");
                        let mut fmt = sheet.style(at);
                        fmt.fill = Some(0xffe19a);
                        sheet.set_style(at, fmt);
                    }
                }
            }
            book
        } else {
            p.output.clone().context("preview unavailable")?
        };
        self.commit(book, job)
    }
}

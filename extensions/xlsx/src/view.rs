use super::*;
use qingban_sheet::office::{
    formula::{Calc, Scalar},
    sheet::query::{Op, Progress, Projection, Query, Rule},
};
use std::sync::Arc;

#[derive(Default, Deserialize, PartialEq)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
pub struct View {
    sheet: Option<usize>,
    header: Option<bool>,
    filter: Option<Filter>,
    sort: Option<usize>,
    #[serde(default)]
    descending: bool,
    total_column: Option<usize>,
    first_column: Option<usize>,
    columns: Option<usize>,
}
#[derive(Deserialize, PartialEq)]
#[serde(deny_unknown_fields)]
struct Filter {
    column: usize,
    #[serde(default)]
    op: Option<String>,
    #[serde(default)]
    value: String,
}
#[derive(Default, Deserialize)]
pub struct Page {
    #[serde(flatten)]
    view: serde_json::Map<String, Value>,
    #[serde(default)]
    offset: usize,
    limit: Option<usize>,
}
pub struct Cached {
    view: View,
    sheet: usize,
    header: usize,
    columns: std::ops::Range<usize>,
    projection: Projection,
}

impl View {
    fn prepare(self, doc: &Document, job: &Job) -> Result<Cached> {
        let num = self.sheet.unwrap_or(1);
        let sheet = doc.ready(num, job)?;
        let (last, end) = sheet.view_extent();
        let first = index(self.first_column.unwrap_or(1), COLS)?;
        let width = self.columns.unwrap_or((end + 1).saturating_sub(first));
        ensure!((1..=COLS - first).contains(&width), "invalid columns");
        let header = usize::from(self.header.unwrap_or(true));
        let mut query = Query {
            header: (header == 1).then_some(0),
            ..Query::default()
        };
        if let Some(f) = &self.filter {
            let op = match f.op.as_deref().unwrap_or("contains") {
                "contains" => Op::Contains,
                "equal" => Op::Equal,
                "excludes" => Op::Excludes,
                "greater" => Op::Greater,
                "atLeast" => Op::AtLeast,
                "less" => Op::Less,
                "atMost" => Op::AtMost,
                "notEqual" => Op::NotEqual,
                "empty" => Op::Empty,
                "nonEmpty" => Op::NonEmpty,
                "duplicate" => Op::Duplicate,
                _ => anyhow::bail!("unknown filter operator"),
            };
            query.rules.push(Rule {
                col: index(f.column, COLS)?,
                op,
                value: f.value.clone(),
            });
        }
        if let Some(sort) = self.sort {
            query.sort = Some((index(sort, COLS)?, self.descending));
        }
        if let Some(col) = self.total_column {
            query.total = Some(index(col, COLS)?);
        }
        job.progress(25);
        let projection = if query.rules.is_empty() && query.sort.is_none() && query.total.is_none()
        {
            Projection {
                rows: Arc::new((0..=last).collect()),
                ..Projection::default()
            }
        } else {
            doc.book.project(
                num - 1,
                &query,
                &Progress {
                    stop: job.stop.clone(),
                    ..Progress::default()
                },
            )?
        };
        job.check()?;
        Ok(Cached {
            view: self,
            sheet: num - 1,
            header,
            columns: first..first + width,
            projection,
        })
    }
}
impl Document {
    fn project(&mut self, view: View, job: &Job) -> Result<()> {
        if self.view.as_ref().is_none_or(|c| c.view != view) {
            self.view = Some(view.prepare(self, job)?);
        }
        Ok(())
    }

    pub fn page(&mut self, params: Page, job: &Job) -> Result<Value> {
        let limit = params.limit.unwrap_or(100);
        ensure!(
            (1..=1024).contains(&limit),
            "page limit must be between 1 and 1024"
        );
        self.project(serde_json::from_value(Value::Object(params.view))?, job)?;
        let Cached {
            sheet,
            header,
            columns,
            projection,
            ..
        } = self.view.as_ref().unwrap();
        ensure!(columns.len() <= 256, "select at most 256 columns");
        let total = projection.rows.len().saturating_sub(*header);
        let start = *header + params.offset.min(total);
        let end = (start + limit).min(projection.rows.len());
        let data = &self.book.sheets[*sheet];
        let mut calc = Calc::workbook(&self.book, *sheet).cancellable(&job.stop);
        let mut bytes = 0;
        let mut cells = |row| -> Result<Vec<String>> {
            data.prepare(row..row + 1, &job.stop)?;
            job.check()?;
            columns
                .clone()
                .map(|col| {
                    let value = calc.display((row, col));
                    bytes += value.len() + 3;
                    ensure!(
                        bytes < 1024 * 1024,
                        "page exceeds 1 MiB, reduce the page size"
                    );
                    Ok(value)
                })
                .collect()
        };
        let headers = if *header > 0 { cells(0)? } else { Vec::new() };
        let mut rows = Vec::with_capacity(end - start);
        for row in &projection.rows[start..end] {
            rows.push(json!({"key":format!("r{}",row+1),"cells":cells(*row)?}));
        }
        job.check()?;
        Ok(
            json!({"rows":rows,"headers":headers,"total":total,"summary":projection.sum,
            "numbers":projection.numbers,"cached":projection.cached,"revision":self.revision}),
        )
    }

    /// A view export is a values-only copy. Save the book to preserve formulas.
    pub fn export(&mut self, path: &Path, view: View, job: &Job) -> Result<Value> {
        check_path(path, "xlsx", true)?;
        self.project(view, job)?;
        let cached = self.view.as_ref().unwrap();
        let rows = &cached.projection.rows;
        let n = rows.len();
        ensure!(
            n * cached.columns.len() <= 2_000_000,
            "export limited to 2 million cells"
        );
        let mut out = blank(job)?;
        let dest = &mut out.sheets[0];
        let src = &self.book.sheets[cached.sheet];
        let mut calc = Calc::workbook(&self.book, cached.sheet).cancellable(&job.stop);
        let mut bytes = 0;
        for (i, &row) in rows.iter().enumerate() {
            if i % 256 == 0 {
                job.progress(30 + 50 * i / n);
            }
            job.check()?;
            src.prepare(row..row + 1, &job.stop)?;
            for (j, col) in cached.columns.clone().enumerate() {
                let at = (row, col);
                let (value, literal) = match calc.value(at) {
                    Ok(Scalar::Number(v)) if v.is_finite() && !src.is_date(at) => {
                        (v.to_string(), false)
                    }
                    Ok(Scalar::Blank) => continue,
                    _ => (calc.display(at), true),
                };
                bytes += value.len();
                ensure!(bytes <= 96 * 1024 * 1024, "export text exceeds 96 MiB");
                dest.write_value((i, j), value, literal)?;
            }
        }
        job.progress(90);
        persist(&out, path, job)?;
        Ok(json!({"total":n.saturating_sub(cached.header)}))
    }
}

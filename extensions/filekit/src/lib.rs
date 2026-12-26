#![forbid(unsafe_code)]
mod scan;
use anyhow::{Context, ensure};
use scan::{Options, Page, Scan};
use serde::Deserialize;
use serde_json::json;
use std::{collections::HashMap, path::PathBuf, sync::atomic::Ordering::Relaxed};

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", deny_unknown_fields)]
enum Call {
    Scan {
        path: PathBuf,
        #[serde(default)]
        options: Options,
    },
    Children {
        id: u64,
        key: String,
        #[serde(default)]
        options: Page,
    },
    Largest {
        id: u64,
        #[serde(default)]
        options: Page,
    },
    Close {
        id: u64,
    },
}
pub fn serve() -> std::io::Result<()> {
    let mut scans = HashMap::<u64, Scan>::new();
    let mut serial = 0u64;
    louvre_worker::serve(move |call: Call, job| {
        scans.retain(|_, s| !s.cancelled.load(Relaxed));
        match call {
            Call::Scan { path, options } => {
                ensure!(scans.len() < 4, "close a previous scan first");
                let data = Scan::collect(&path, options, job)?;
                serial += 1;
                let info = data.info(serial);
                scans.insert(serial, data);
                Ok(info)
            }
            Call::Children { id, key, options } => {
                scans
                    .get(&id)
                    .context("scan closed")?
                    .page(Some(&key), options, job)
            }
            Call::Largest { id, options } => scans
                .get(&id)
                .context("scan closed")?
                .page(None, options, job),
            Call::Close { id } => Ok(json!(scans.remove(&id).is_some())),
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use louvre_worker::Job;
    use std::fs;
    #[test]
    fn counts_recursive_bytes_without_following_links() -> anyhow::Result<()> {
        let tmp = tempfile::tempdir()?;
        let dir = tmp.path();
        fs::create_dir(dir.join("资料"))?;
        fs::write(dir.join("a.txt"), [1; 20])?;
        fs::write(dir.join("资料/c.txt"), [2; 43])?;
        fs::write(dir.join(".hidden"), [3; 80])?;
        #[cfg(unix)]
        std::os::unix::fs::symlink(dir, dir.join("资料/recursive"))?;
        let job = Job::default();
        let data = Scan::collect(dir, Options::default(), &job)?;
        assert_eq!(data.info(1)["root"]["bytes"], 63);
        #[cfg(unix)]
        assert_eq!(data.info(1)["links"], 1);
        let children = data.page(Some("n1"), Page::default(), &job)?;
        assert_eq!(children["entries"][0]["name"], "资料");
        let page = serde_json::from_value(json!({"offset":1,"limit":1,"search":".TXT"}))?;
        assert_eq!(data.page(None, page, &job)?["entries"][0]["bytes"], 20);
        let limit = serde_json::from_value(json!({"maxEntries":1}))?;
        assert_eq!(Scan::collect(dir, limit, &job)?.info(2)["truncated"], true);
        job.stop.store(true, Relaxed);
        assert!(Scan::collect(dir, Options::default(), &job).is_err());
        Ok(())
    }
}

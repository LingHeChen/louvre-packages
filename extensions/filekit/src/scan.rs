//! Counts apparent bytes by directory entry. Never descends into links,
//! Windows reparse points or special files. All paths come from read_dir.
use anyhow::{Context, Result, ensure};
use louvre_worker::Job;
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    fs::{self, Metadata},
    path::{Path, PathBuf},
    sync::{Arc, atomic::AtomicBool},
};

#[derive(Default, Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
pub struct Options {
    max_entries: Option<usize>,
    max_depth: Option<usize>,
    #[serde(default)]
    include_hidden: bool,
}

pub struct Node {
    path: PathBuf,
    folder: bool,
    pub bytes: u64,
    children: Vec<usize>,
}
impl Node {
    fn name(&self) -> &str {
        self.path
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or_else(|| self.path.to_str().unwrap_or(""))
    }
    pub fn json(&self, key: usize) -> Value {
        json!({"key":format!("n{}",key+1),"name":self.name(),"path":self.path,"directory":self.folder,
            "bytes":self.bytes,"children":self.children.len()})
    }
}

pub struct Scan {
    pub nodes: Vec<Node>,
    largest: Vec<usize>,
    skipped: usize,
    links: usize,
    truncated: bool,
    pub cancelled: Arc<AtomicBool>,
}

fn link(m: &Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if m.file_attributes() & 0x400 != 0 {
            return true;
        }
    }
    m.file_type().is_symlink()
}
fn hidden(name: &str, _m: &Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if _m.file_attributes() & 2 != 0 {
            return true;
        }
    }
    name.starts_with('.')
}
impl Scan {
    pub fn collect(root: &Path, options: Options, job: &Job) -> Result<Self> {
        let max = options.max_entries.unwrap_or(100_000);
        let depth_limit = options.max_depth.unwrap_or(64);
        ensure!(
            (1..=250_000).contains(&max) && (1..=128).contains(&depth_limit),
            "invalid scan limit"
        );
        ensure!(
            root.is_absolute() && root.to_str().is_some(),
            "an absolute UTF-8 path is required"
        );
        let metadata = root.symlink_metadata()?;
        ensure!(
            metadata.is_dir() && !link(&metadata),
            "choose a directory, not a link"
        );
        let mut result = Self {
            nodes: vec![Node {
                path: root.to_owned(),
                folder: true,
                bytes: 0,
                children: Vec::new(),
            }],
            largest: Vec::new(),
            skipped: 0,
            links: 0,
            truncated: false,
            cancelled: job.stop.clone(),
        };
        let mut pending = vec![(0, 0)];
        let mut path_bytes = 0;
        let mut visited = 0;
        'walk: while let Some((parent, depth)) = pending.pop() {
            job.check()?;
            let dir = &result.nodes[parent].path;
            if depth >= depth_limit {
                result.truncated = true;
                continue;
            }
            let entries = match dir.symlink_metadata().and_then(|m| {
                if link(&m) || !m.is_dir() {
                    return Err(std::io::Error::other("directory changed"));
                }
                fs::read_dir(dir)
            }) {
                Ok(it) => it,
                Err(e) if parent == 0 => return Err(e.into()),
                Err(_) => {
                    result.skipped += 1;
                    continue;
                }
            };
            for next in entries {
                job.check()?;
                visited += 1;
                if visited > max {
                    result.truncated = true;
                    break 'walk;
                }
                if visited % 128 == 0 {
                    job.progress(visited * 90 / max);
                }
                let Ok(entry) = next else {
                    result.skipped += 1;
                    continue;
                };
                let path = entry.path();
                let name = entry.file_name();
                let Some(name) = name.to_str() else {
                    result.skipped += 1;
                    continue;
                };
                let Ok(m) = path.symlink_metadata() else {
                    result.skipped += 1;
                    continue;
                };
                if link(&m) {
                    result.links += 1;
                    continue;
                }
                if !options.include_hidden && hidden(name, &m) {
                    continue;
                }
                if !m.is_file() && !m.is_dir() {
                    result.skipped += 1;
                    continue;
                }
                path_bytes += path.as_os_str().len();
                if path_bytes > 48 << 20 {
                    result.truncated = true;
                    break 'walk;
                }
                let idx = result.nodes.len();
                if m.is_dir() {
                    pending.push((idx, depth + 1));
                } else {
                    result.largest.push(idx);
                }
                result.nodes.push(Node {
                    path,
                    folder: m.is_dir(),
                    bytes: if m.is_dir() { 0 } else { m.len() },
                    children: Vec::new(),
                });
                result.nodes[parent].children.push(idx);
            }
        }
        job.progress(92);
        let nodes = &mut result.nodes;
        // A directory is encountered before all its children, so a reverse
        // pass is sufficient for exact totals without recursive calls.
        for i in (0..nodes.len()).rev() {
            job.check()?;
            if !nodes[i].folder {
                continue;
            }
            let mut children = std::mem::take(&mut nodes[i].children);
            let mut sum = 0u64;
            for &child in &children {
                sum = sum
                    .checked_add(nodes[child].bytes)
                    .context("directory size overflow")?;
            }
            ensure!(sum < (1 << 53), "size exceeds exact Luau integer range");
            sort(nodes, &mut children);
            nodes[i].bytes = sum;
            nodes[i].children = children;
        }
        sort(nodes, &mut result.largest);
        job.check()?;
        job.progress(99);
        Ok(result)
    }
    pub fn info(&self, id: u64) -> Value {
        json!({"id":id,"root":self.nodes[0].json(0),"files":self.largest.len(),
            "directories":self.nodes.len()-self.largest.len()-1,"truncated":self.truncated,
            "skipped":self.skipped,"links":self.links})
    }
    pub fn page(&self, parent: Option<&str>, options: Page, job: &Job) -> Result<Value> {
        let ids = match parent {
            None => &self.largest,
            Some(key) => {
                let idx = key
                    .strip_prefix('n')
                    .and_then(|s| s.parse::<usize>().ok())
                    .and_then(|n| n.checked_sub(1))
                    .context("invalid node key")?;
                let node = self.nodes.get(idx).context("unknown directory")?;
                ensure!(node.folder, "node is a file");
                &node.children
            }
        };
        let limit = options.limit.unwrap_or(100);
        ensure!(
            (1..=500).contains(&limit),
            "limit must be between 1 and 500"
        );
        let needle = options.search.unwrap_or_default().to_lowercase();
        let mut entries = Vec::new();
        let mut total = 0;
        let mut bytes = 0;
        for &id in ids {
            job.check()?;
            let n = &self.nodes[id];
            if options.directories_only && !n.folder
                || !needle.is_empty() && !n.name().to_lowercase().contains(&needle)
            {
                continue;
            }
            if total >= options.offset && entries.len() < limit {
                bytes += n.path.as_os_str().len() + n.name().len() + 128;
                ensure!(bytes < 1024 * 1024, "request fewer entries");
                entries.push(n.json(id));
            }
            total += 1;
        }
        Ok(json!({"total":total,"entries":entries}))
    }
}
fn sort(nodes: &[Node], ids: &mut [usize]) {
    ids.sort_unstable_by(|&i, &j| {
        nodes[j]
            .bytes
            .cmp(&nodes[i].bytes)
            .then_with(|| nodes[i].path.cmp(&nodes[j].path))
    });
}

#[derive(Default, Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
pub struct Page {
    #[serde(default)]
    offset: usize,
    limit: Option<usize>,
    search: Option<String>,
    #[serde(default)]
    directories_only: bool,
}

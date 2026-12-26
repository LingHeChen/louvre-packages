//! Host requests must finish in a few seconds. Keep mutable documents on one
//! ordered worker thread and let the host poll without waiting for a file read.
#![forbid(unsafe_code)]
use anyhow::{Result, ensure};
use serde::{Deserialize, de::DeserializeOwned};
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    io,
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, AtomicUsize, Ordering::Relaxed},
        mpsc::{SyncSender, sync_channel},
    },
};

const CAPACITY: usize = 16;

#[derive(Default)]
pub struct Job {
    pub stop: Arc<AtomicBool>,
    progress: AtomicUsize,
    result: Mutex<Option<Result<Value, String>>>,
}

impl Job {
    pub fn check(&self) -> Result<()> {
        ensure!(!self.stop.load(Relaxed), "cancelled");
        Ok(())
    }
    pub fn progress(&self, percent: usize) {
        self.progress.fetch_max(percent.min(100), Relaxed);
    }
}

pub fn check_path(path: &Path, ext: &str, writing: bool) -> Result<()> {
    ensure!(path.is_absolute(), "an absolute file path is required");
    ensure!(
        path.extension()
            .is_some_and(|x| x.eq_ignore_ascii_case(ext)),
        "expected .{ext}"
    );
    if writing {
        ensure!(!path.try_exists()?, "destination already exists");
    } else {
        ensure!(path.metadata()?.is_file(), "expected a regular file");
    }
    Ok(())
}

/// Only small commands and results are queued. A terminal poll consumes its job.
#[derive(Deserialize)]
#[serde(
    tag = "method",
    content = "params",
    rename_all = "snake_case",
    deny_unknown_fields
)]
enum Call<T> {
    Start(T),
    Poll { id: u64 },
    Cancel { id: u64 },
}

struct Queue<T> {
    next: u64,
    pending: HashMap<u64, Arc<Job>>,
    tx: SyncSender<(T, Arc<Job>)>,
}

impl<T: Send + 'static> Queue<T> {
    fn new(mut handler: impl FnMut(T, &Job) -> Result<Value> + Send + 'static) -> io::Result<Self> {
        let (tx, rx) = sync_channel::<(T, Arc<Job>)>(CAPACITY);
        std::thread::Builder::new()
            .name("louvre-worker".into())
            .stack_size(8 << 20)
            .spawn(move || {
                for (command, job) in rx {
                    if job.check().is_err() {
                        continue;
                    }
                    let output = handler(command, &job)
                        .and_then(|value| {
                            ensure!(
                                serde_json::to_vec(&value)?.len() < louvre_native::MAX_FRAME - 256,
                                "result exceeds 1 MiB, request a smaller page"
                            );
                            Ok(value)
                        })
                        .map_err(|e| format!("{e:#}").chars().take(2048).collect());
                    *job.result.lock().unwrap() = Some(output);
                }
            })?;
        Ok(Self {
            next: 0,
            pending: HashMap::new(),
            tx,
        })
    }

    fn handle(&mut self, call: Call<T>) -> Result<Value, String> {
        match call {
            Call::Start(command) => {
                if self.pending.len() >= CAPACITY {
                    return Err("too many unfinished requests".into());
                }
                self.next += 1;
                let id = self.next;
                let job = Arc::new(Job::default());
                self.tx
                    .try_send((command, job.clone()))
                    .map_err(|_| "worker is busy or unavailable")?;
                self.pending.insert(id, job);
                Ok(json!({"id":id}))
            }
            Call::Poll { id } => {
                let job = self.pending.get(&id).ok_or("unknown or completed job")?;
                let output = job.result.lock().unwrap().take();
                let Some(output) = output else {
                    return Ok(json!({"status":"running","progress":job.progress.load(Relaxed)}));
                };
                self.pending.remove(&id);
                Ok(match output {
                    Ok(result) => json!({"status":"done","result":result}),
                    Err(error) => json!({"status":"error","error":error}),
                })
            }
            Call::Cancel { id } => {
                if let Some(job) = self.pending.remove(&id) {
                    job.stop.store(true, Relaxed);
                    return Ok(json!(true));
                }
                Ok(json!(false))
            }
        }
    }
}

impl<T> Drop for Queue<T> {
    fn drop(&mut self) {
        for job in self.pending.values() {
            job.stop.store(true, Relaxed)
        }
    }
}

pub fn serve<T: DeserializeOwned + Send + 'static>(
    handler: impl FnMut(T, &Job) -> Result<Value> + Send + 'static,
) -> io::Result<()> {
    let mut queue = Queue::new(handler)?;
    louvre_native::serve(move |call| queue.handle(call))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{Duration, Instant};
    #[test]
    fn bounded_cancel_then_consume_once() {
        let mut queue = Queue::new(|cmd, job| {
            if cmd == 0 {
                while job.check().is_ok() {
                    std::thread::sleep(Duration::from_millis(1));
                }
            }
            Ok(json!(cmd))
        })
        .unwrap();
        for i in 0..CAPACITY {
            assert_eq!(queue.handle(Call::Start(i)).unwrap()["id"], i + 1);
        }
        assert!(queue.handle(Call::Start(20)).is_err());
        assert_eq!(queue.handle(Call::Cancel { id: 1 }).unwrap(), true);
        assert!(queue.handle(Call::Poll { id: 1 }).is_err());
        let start = Instant::now();
        loop {
            let reply = queue.handle(Call::Poll { id: 2 }).unwrap();
            if reply["status"] == "done" {
                assert_eq!(reply["result"], 1);
                break;
            }
            assert!(start.elapsed() < Duration::from_secs(5));
            std::thread::yield_now();
        }
        assert!(queue.handle(Call::Poll { id: 2 }).is_err());
    }
}

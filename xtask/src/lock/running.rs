//! The runs that started: a folder with a file per run, which holds what it needs and stays locked for as
//! long as it lives, so the kernel takes a killed run off it.

use std::fs::{self, File, OpenOptions};
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};

use anyhow::{Context as _, Result};
use serde::{Deserialize, Serialize};

use super::admission::{Need, Started};
use super::{Holder, now_secs, try_lock};

#[derive(Serialize, Deserialize)]
pub(super) struct Entry {
    pub holder: Holder,
    pub need: Need,
}

/// This run among those that started, until its last copy is dropped.
#[derive(Clone)]
pub(super) struct Running(Arc<Own>);

struct Own {
    folder: PathBuf,
    path: PathBuf,
    _file: File,
}

/// What stands after the name of a run's file that says how much memory it holds now.
const HOLDS: &str = "mb";

impl Running {
    pub(super) fn register(folder: &Path, holder: Holder, need: Need) -> Result<Self> {
        static COUNT: AtomicU64 = AtomicU64::new(0);
        fs::create_dir_all(folder)
            .with_context(|| format!("cannot create {}", folder.display()))?;
        let count = COUNT.fetch_add(1, Ordering::Relaxed);
        let path = folder.join(format!("{}-{count}.run", std::process::id()));
        let mut file = OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .open(&path)
            .with_context(|| format!("cannot create {}", path.display()))?;
        try_lock(&file, &path)?;
        serde_json::to_writer(&file, &Entry { holder, need })?;
        file.flush()?;
        Ok(Self(Arc::new(Own {
            folder: folder.to_owned(),
            path,
            _file: file,
        })))
    }

    /// Tells the others how much memory this run holds now.
    pub(super) fn holds(&self, mb: u64) {
        // Without it they count what it may take, which only makes them wait longer.
        let _ = fs::write(self.0.path.with_extension(HOLDS), mb.to_string());
    }

    pub(super) fn is_alone(&self) -> bool {
        all(&self.0.folder).is_ok_and(|all| all.len() <= 1)
    }
}

impl Drop for Own {
    fn drop(&mut self) {
        let _ = fs::remove_file(self.path.with_extension(HOLDS));
        let _ = fs::remove_file(&self.path);
    }
}

/// Every run that started and lives, the oldest first.
pub(super) fn all(folder: &Path) -> Result<Vec<(Entry, Started)>> {
    let mut found = Vec::new();
    let entries = match fs::read_dir(folder) {
        Ok(entries) => entries,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(found),
        Err(error) => {
            return Err(error).with_context(|| format!("cannot read {}", folder.display()));
        }
    };
    for path in entries.filter_map(|entry| Some(entry.ok()?.path())) {
        if path.extension().is_none_or(|it| it != "run") {
            continue;
        }
        let Ok(file) = File::open(&path) else {
            continue;
        };
        if try_lock(&file, &path)? {
            let _ = fs::remove_file(path.with_extension(HOLDS));
            let _ = fs::remove_file(&path);
            continue;
        }
        let Some(entry) = fs::read(&path)
            .ok()
            .and_then(|text| serde_json::from_slice::<Entry>(&text).ok())
        else {
            continue;
        };
        let holds_mb = fs::read_to_string(path.with_extension(HOLDS))
            .ok()
            .and_then(|mb| mb.parse().ok())
            .unwrap_or(0);
        let started = Started {
            need: entry.need,
            holds_mb,
            since_millis: now_secs().saturating_sub(entry.holder.started_at_secs) * 1000,
        };
        found.push((entry, started));
    }
    found.sort_by_key(|(entry, _)| (entry.holder.started_at_secs, entry.holder.pid));
    Ok(found)
}

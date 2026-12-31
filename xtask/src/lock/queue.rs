//! The line of runs waiting for a lock: a folder with one ticket file per waiting run.
//!
//! A ticket says when a run came, where from and what it needs ([`super::admission`] decides who starts).
//! Each run holds a flock on its ticket, so the kernel lets go of it however the run ends and the next
//! waiter removes the ticket. A waiting run also touches its
//! ticket at every look, so one that is suspended is passed over instead of holding up the line.

use std::fs::{self, File, OpenOptions};
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, SystemTime};

use anyhow::{Context as _, Result};
use serde::{Deserialize, Serialize};

use super::admission::Need;
use super::try_lock;

/// How long a ticket counts without a touch; far longer than a waiter takes between two looks.
const SUSPENDED: Duration = Duration::from_secs(30);

/// What a run in the line says about itself.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub(super) struct Waiting {
    pub need: Need,
    pub worktree: PathBuf,
    pub process: u32,
    pub since_secs: u64,
}

/// A place in the line, given up on drop.
pub(super) struct Place {
    folder: PathBuf,
    ticket: Ticket,
    file: File,
}

/// A ticket's file name: runs are served by number, and by process where two took one at once.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
struct Ticket {
    number: u64,
    process: u32,
    count: u64,
}

impl Ticket {
    fn parse(name: &str) -> Option<Self> {
        let mut parts = name.split('-');
        let ticket = Self {
            number: parts.next()?.parse().ok()?,
            process: parts.next()?.parse().ok()?,
            count: parts.next()?.parse().ok()?,
        };
        parts.next().is_none().then_some(ticket)
    }

    fn name(self) -> String {
        format!("{}-{}-{}", self.number, self.process, self.count)
    }
}

impl Place {
    /// A place behind everyone in `folder` for `waiting`.
    pub(super) fn join(folder: &Path, waiting: &Waiting) -> Result<Self> {
        static COUNT: AtomicU64 = AtomicU64::new(0);
        fs::create_dir_all(folder)
            .with_context(|| format!("cannot create {}", folder.display()))?;
        let last = tickets(folder)?.into_iter().map(|ticket| ticket.number);
        let ticket = Ticket {
            number: last.max().unwrap_or(0) + 1,
            process: std::process::id(),
            count: COUNT.fetch_add(1, Ordering::Relaxed),
        };
        // Locked before it gets its name, so no one finds it unlocked and takes it for abandoned.
        let unnamed = folder.join(format!("new-{}", ticket.name()));
        let mut file = OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .open(&unnamed)
            .with_context(|| format!("cannot create {}", unnamed.display()))?;
        serde_json::to_writer(&file, waiting)?;
        file.flush()?;
        try_lock(&file, &unnamed)?;
        let path = folder.join(ticket.name());
        fs::rename(&unnamed, &path).with_context(|| format!("cannot create {}", path.display()))?;
        Ok(Self {
            folder: folder.to_owned(),
            ticket,
            file,
        })
    }

    /// Every live run in the line, first come first, and where this one stands. A ticket of an xtask from
    /// before tickets said this says none. Removes the tickets of runs that ended.
    pub(super) fn line(&self) -> Result<(Vec<Option<Waiting>>, usize)> {
        self.file.set_modified(SystemTime::now())?;
        let mut line = Vec::new();
        let mut own = 0;
        let mut all = tickets(&self.folder)?;
        all.sort_unstable();
        for ticket in all {
            let path = self.folder.join(ticket.name());
            if ticket == self.ticket {
                own = line.len();
            } else if !waits(&path)? {
                continue;
            }
            let said = fs::read(&path).ok();
            line.push(said.and_then(|text| serde_json::from_slice(&text).ok()));
        }
        Ok((line, own))
    }
}

impl Drop for Place {
    fn drop(&mut self) {
        let _ = fs::remove_file(self.folder.join(self.ticket.name()));
    }
}

fn tickets(folder: &Path) -> Result<Vec<Ticket>> {
    let entries =
        fs::read_dir(folder).with_context(|| format!("cannot read {}", folder.display()))?;
    Ok(entries
        .filter_map(|entry| Ticket::parse(entry.ok()?.file_name().to_str()?))
        .collect())
}

/// Whether the run of the ticket at `path` still waits its turn.
fn waits(path: &Path) -> Result<bool> {
    // It got its turn or gave up since the folder was read.
    let Ok(file) = File::open(path) else {
        return Ok(false);
    };
    if try_lock(&file, path)? {
        let _ = fs::remove_file(path);
        return Ok(false);
    }
    // A clock set back leaves a touch in the future, which is as recent as any.
    let untouched = file.metadata()?.modified()?.elapsed().ok();
    Ok(untouched.is_none_or(|untouched| untouched < SUSPENDED))
}

/// Whether anybody waits in `folder`.
pub(super) fn anybody_waits(folder: &Path) -> Result<bool> {
    if !folder.exists() {
        return Ok(false);
    }
    for ticket in tickets(folder)? {
        if waits(&folder.join(ticket.name()))? {
            return Ok(true);
        }
    }
    Ok(false)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn waiting() -> Waiting {
        Waiting {
            need: Need {
                memory_mb: 1,
                peak_mb: 1,
                daemon_mb: 0,
                cores: 1,
                millis: None,
            },
            worktree: PathBuf::from("/w"),
            process: 7,
            since_secs: 0,
        }
    }

    fn stands(place: &Place) -> usize {
        place.line().unwrap().1
    }

    #[test]
    fn places_are_served_in_the_order_they_were_taken() {
        let dir = tempfile::tempdir().unwrap();
        let places: Vec<Place> = (0..12)
            .map(|_| Place::join(dir.path(), &waiting()).unwrap())
            .collect();
        assert_eq!(stands(&places[11]), 11);
        assert_eq!(places[0].line().unwrap().0, vec![Some(waiting()); 12]);
        for place in places {
            assert_eq!(stands(&place), 0);
        }
    }

    #[test]
    fn a_ticket_whose_run_was_killed_is_removed() {
        let dir = tempfile::tempdir().unwrap();
        // The kernel drops a killed run's flock and leaves its file.
        fs::write(dir.path().join("1-1-0"), "").unwrap();
        let place = Place::join(dir.path(), &waiting()).unwrap();
        assert_eq!(stands(&place), 0);
        assert!(!dir.path().join("1-1-0").exists());
    }

    /// Other worktrees can run an xtask from before a ticket said what its run needs.
    #[test]
    fn an_empty_ticket_keeps_its_place_and_says_it_needs_something_unknown() {
        let dir = tempfile::tempdir().unwrap();
        let old = File::create(dir.path().join("1-1-0")).unwrap();
        old.lock().unwrap();
        let place = Place::join(dir.path(), &waiting()).unwrap();
        assert_eq!(place.line().unwrap(), (vec![None, Some(waiting())], 1));
    }

    #[test]
    fn a_suspended_run_is_passed_and_keeps_its_place_for_when_it_wakes() {
        let dir = tempfile::tempdir().unwrap();
        let suspended = Place::join(dir.path(), &waiting()).unwrap();
        let next = Place::join(dir.path(), &waiting()).unwrap();
        assert_eq!(stands(&next), 1);

        suspended
            .file
            .set_modified(SystemTime::now() - SUSPENDED)
            .unwrap();

        assert_eq!(stands(&next), 0);
        assert_eq!(stands(&suspended), 0);
        assert_eq!(stands(&next), 1);
    }
}

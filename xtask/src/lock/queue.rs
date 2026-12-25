//! The line of runs waiting for a lock: a folder with one ticket file per waiting run.
//!
//! A ticket only says whose turn it is; the lock itself keeps two builds apart, so a wrong order
//! never lets two of them run. Each run holds a flock on its ticket, so the kernel lets go of it
//! however the run ends and the next waiter removes the ticket. A waiting run also touches its
//! ticket at every look, so one that is suspended is passed over instead of holding up the line.
//! A worktree from before the queue has no ticket and tries the lock beside the run at the front.

use std::fs::{self, File, OpenOptions};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, SystemTime};

use anyhow::{Context as _, Result};

use super::try_lock;

/// How long a ticket counts without a touch; far longer than a waiter takes between two looks.
const SUSPENDED: Duration = Duration::from_secs(30);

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
    /// A place behind everyone in `folder`.
    pub(super) fn join(folder: &Path) -> Result<Self> {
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
        let file = OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .open(&unnamed)
            .with_context(|| format!("cannot create {}", unnamed.display()))?;
        try_lock(&file, &unnamed)?;
        let path = folder.join(ticket.name());
        fs::rename(&unnamed, &path).with_context(|| format!("cannot create {}", path.display()))?;
        Ok(Self {
            folder: folder.to_owned(),
            ticket,
            file,
        })
    }

    /// A snapshot for the waiter, excluding suspended and abandoned tickets.
    pub(super) fn ahead(&self) -> Result<usize> {
        let mut count = 0;
        for ticket in tickets(&self.folder)? {
            if ticket < self.ticket && waits(&self.folder.join(ticket.name()))? {
                count += 1;
            }
        }
        Ok(count)
    }

    /// Whether no live run is ahead. Removes the tickets ahead whose runs have ended.
    pub(super) fn is_next(&self) -> Result<bool> {
        self.file.set_modified(SystemTime::now())?;
        for ahead in tickets(&self.folder)? {
            if ahead < self.ticket && waits(&self.folder.join(ahead.name()))? {
                return Ok(false);
            }
        }
        Ok(true)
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn places_are_served_in_the_order_they_were_taken() {
        let dir = tempfile::tempdir().unwrap();
        let places: Vec<Place> = (0..12).map(|_| Place::join(dir.path()).unwrap()).collect();
        assert_eq!(places[11].ahead().unwrap(), 11);
        for place in places {
            assert!(place.is_next().unwrap());
        }
    }

    #[test]
    fn a_ticket_whose_run_was_killed_is_removed() {
        let dir = tempfile::tempdir().unwrap();
        // The kernel drops a killed run's flock and leaves its file.
        fs::write(dir.path().join("1-1-0"), "").unwrap();
        let place = Place::join(dir.path()).unwrap();
        assert!(place.is_next().unwrap());
        assert!(!dir.path().join("1-1-0").exists());
    }

    #[test]
    fn a_suspended_run_is_passed_and_keeps_its_place_for_when_it_wakes() {
        let dir = tempfile::tempdir().unwrap();
        let suspended = Place::join(dir.path()).unwrap();
        let next = Place::join(dir.path()).unwrap();
        assert!(!next.is_next().unwrap());

        suspended
            .file
            .set_modified(SystemTime::now() - SUSPENDED)
            .unwrap();

        assert!(next.is_next().unwrap());
        assert!(suspended.is_next().unwrap());
        assert!(!next.is_next().unwrap());
    }
}

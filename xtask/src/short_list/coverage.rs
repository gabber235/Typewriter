//! Which units a change touches: those that ran a line of its files at night. `ready` chooses from the
//! short list by it, and the runs in spare time from everything else.

use std::collections::{BTreeMap, BTreeSet};
use std::sync::{Arc, Mutex, PoisonError};

use anyhow::Result;
use jiff::civil::Date;

use crate::Context;
use crate::night::history::{History, Lines};

/// How many nights back one can be that recorded lines. The last can have ended before it did.
const NIGHTS: usize = 7;

/// The lines each unit ran in the newest night that recorded any.
pub struct Coverage {
    pub night: Date,
    lines: Lines,
}

impl Coverage {
    pub fn newest(history: &History) -> Result<Option<Self>> {
        for night in history.nights()?.into_iter().rev().take(NIGHTS) {
            let lines = history.lines(night)?;
            if !lines.is_empty() {
                return Ok(Some(Self { night, lines }));
            }
        }
        Ok(None)
    }

    /// The nights as the context pins them ([`Context::history`]), read once per process: a run asks for
    /// its selection many times.
    pub fn pinned(ctx: &Context) -> Result<Option<Arc<Self>>> {
        static READ: Mutex<BTreeMap<String, Option<Arc<Coverage>>>> = Mutex::new(BTreeMap::new());
        let Some(commit) = &ctx.history else {
            return Ok(None);
        };
        let mut read = READ.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(known) = read.get(commit) {
            return Ok(known.clone());
        }
        let coverage = Self::newest(&History::Commit(ctx, commit))?.map(Arc::new);
        read.insert(commit.clone(), coverage.clone());
        Ok(coverage)
    }

    /// How many lines of `files` the unit ran, or none when the night did not see it run.
    pub fn touched(&self, unit: &str, files: &BTreeSet<String>) -> Option<usize> {
        let ran = self.lines.get(unit)?;
        Some(
            files
                .iter()
                .filter_map(|file| ran.get(file))
                .map(Vec::len)
                .sum(),
        )
    }

    /// Those of `files` that some unit ran a line of.
    pub fn with_lines(&self, files: &[String]) -> Vec<String> {
        let ran = |file: &String| {
            self.lines
                .values()
                .any(|sources| sources.contains_key(file))
        };
        files.iter().filter(|file| ran(file)).cloned().collect()
    }

    #[cfg(test)]
    pub fn of(night: Date, lines: Lines) -> Self {
        Self { night, lines }
    }
}

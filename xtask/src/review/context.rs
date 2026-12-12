//! A change and both snapshots of its source: the entities it added, removed and modified, which
//! the gating detectors and the investigation tools read.

use std::collections::HashSet;
use std::path::PathBuf;

use anyhow::Result;
use serde::Serialize;

use super::change::{Change, Status};
use super::index::{Entity, EntityKind, Language, Snapshot};
use crate::Context;

/// The change, its head snapshot and the entities it changed, which every detector reads.
pub struct ChangeContext {
    pub change: Change,
    pub head: Snapshot,
    pub change_map: Vec<EntityChange>,
    /// Head entity indexes the change map names.
    changed: HashSet<usize>,
}

impl ChangeContext {
    pub fn load(ctx: &Context, base: Option<&str>) -> Result<Self> {
        let change = Change::load(ctx, base)?;
        let base = Snapshot::at(ctx, &change.base)?;
        let head = Snapshot::head(ctx)?;
        let change_map = change_map(&change, &base, &head);
        let changed = change_map.iter().filter_map(|entry| entry.head).collect();
        Ok(Self {
            change,
            head,
            change_map,
            changed,
        })
    }

    /// Whether `entity` (of the head snapshot) is part of the change.
    pub fn is_changed(&self, entity: &Entity) -> bool {
        self.head
            .index_of(entity)
            .is_some_and(|index| self.changed.contains(&index))
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum EntityChangeKind {
    Added,
    Removed,
    Modified,
}

impl EntityChangeKind {
    pub fn sign(self) -> char {
        match self {
            Self::Added => '+',
            Self::Removed => '-',
            Self::Modified => '~',
        }
    }
}

/// One function, type or test the change added, removed or changed.
#[derive(Clone, Serialize)]
pub struct EntityChange {
    pub change: EntityChangeKind,
    pub qualified: String,
    pub kind: EntityKind,
    pub file: PathBuf,
    pub line: u32,
    /// Lines of the entity the change added, rewrote or removed.
    pub changed_lines: usize,
    #[serde(skip)]
    pub head: Option<usize>,
}

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Severity {
    Gate,
    Flag,
}

/// A detector hit on a changed line, with the hint that says what to do about it.
#[derive(Serialize)]
pub struct Finding {
    pub detector: &'static str,
    pub file: PathBuf,
    pub line: u32,
    pub message: String,
    pub fix: String,
    pub severity: Severity,
}

/// Added, removed and modified entities of every changed source file.
fn change_map(change: &Change, base: &Snapshot, head: &Snapshot) -> Vec<EntityChange> {
    let mut map = Vec::new();
    for file in &change.files {
        if Language::of(&file.path).is_none() {
            continue;
        }
        let base_path = file.from.as_deref().unwrap_or(&file.path);
        if file.status != Status::Deleted {
            for index in head.file_range(&file.path) {
                let entity = &head.entities[index];
                let changed_lines = file
                    .added
                    .iter()
                    .filter(|line| (entity.start..=entity.end).contains(*line))
                    .count();
                let entry = match base.counterpart_in(base_path, entity) {
                    None => Some(EntityChangeKind::Added),
                    Some(before) if before.fingerprint != entity.fingerprint => {
                        Some(EntityChangeKind::Modified)
                    }
                    Some(_) => None,
                };
                if let Some(kind) = entry {
                    map.push(EntityChange {
                        change: kind,
                        qualified: entity.qualified.clone(),
                        kind: entity.kind,
                        file: entity.file.clone(),
                        line: entity.start,
                        changed_lines,
                        head: Some(index),
                    });
                }
            }
        }
        if file.status != Status::Added {
            for index in base.file_range(base_path) {
                let entity = &base.entities[index];
                if head.counterpart_in(&file.path, entity).is_none() {
                    map.push(EntityChange {
                        change: EntityChangeKind::Removed,
                        qualified: entity.qualified.clone(),
                        kind: entity.kind,
                        file: entity.file.clone(),
                        line: entity.start,
                        changed_lines: (entity.end - entity.start + 1) as usize,
                        head: None,
                    });
                }
            }
        }
    }
    map
}

//! `harness/short-list.toml`: the list as the night job commits it, one unit per entry with its price
//! and why it is there.

use std::collections::BTreeMap;
use std::fs;

use anyhow::{Context as _, Result};
use jiff::civil::Date;
use serde::{Deserialize, Serialize};

use super::Part;
use crate::Context;

/// Relative to the repository root.
pub const SHORT_LIST: &str = "harness/short-list.toml";

const HEADER: &str = "\
# The tests that run before a merge. The night job writes this file from harness/test-rules.toml and
# what it measured; a pull request that touches it is refused. `cargo xtask why <test>` explains a line.
";

/// The rule that gave a unit its place.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum Rule {
    /// A person named it for a promise.
    Core,
    /// It saw a real mistake the list missed.
    Earned,
    /// It runs the most lines that nothing else on the list runs, for its time.
    Breadth,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Place {
    pub unit: String,
    /// The price it was given, which moves only when the measured one is far off.
    pub millis: u64,
    pub rule: Rule,
    pub why: String,
    /// The night that gave it this place.
    pub since: Date,
}

/// The places of every part, each part in the order of its units' names.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(transparent)]
pub struct ShortList(BTreeMap<Part, Vec<Place>>);

impl ShortList {
    /// The committed list, or an empty one before the first night wrote it.
    pub fn load(ctx: &Context) -> Result<Self> {
        let path = ctx.root.join(SHORT_LIST);
        match fs::read_to_string(&path) {
            Ok(text) => Self::parse(&text),
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(Self::default()),
            Err(error) => Err(error).with_context(|| format!("cannot read {}", path.display())),
        }
    }

    pub fn parse(text: &str) -> Result<Self> {
        toml::from_str(text).with_context(|| format!("{SHORT_LIST} is invalid"))
    }

    pub fn places(&self, part: Part) -> &[Place] {
        self.0.get(&part).map_or(&[], Vec::as_slice)
    }

    pub fn set(&mut self, part: Part, mut places: Vec<Place>) {
        places.sort_by(|a, b| a.unit.cmp(&b.unit));
        self.0.insert(part, places);
    }

    pub fn render(&self) -> Result<String> {
        Ok(format!("{HEADER}\n{}", toml::to_string(self)?))
    }
}

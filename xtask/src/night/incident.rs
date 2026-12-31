//! Something a night found broken, kept until it is fixed and for as long as it earns a test a place
//! on the short list. All of them together are `incidents.json` on the `test-history` branch.

use std::collections::BTreeSet;

use clap::ValueEnum;
use jiff::civil::Date;
use serde::{Deserialize, Serialize};

use crate::short_list::{Part, TestId};

/// What one night runner runs.
#[derive(
    Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, ValueEnum, Serialize, Deserialize,
)]
#[serde(rename_all = "kebab-case")]
pub enum Section {
    Kotlin,
    Panel,
    Rust,
    JourneysBrowser,
    JourneysGame,
    Desktop,
    Scale,
    /// The full deployment.
    Full,
}

impl Section {
    /// Whether what it prints can hold a real secret: the full deployment reads those of its cluster.
    pub fn holds_secrets(self) -> bool {
        self == Self::Full
    }

    /// The short list its tests can be on.
    pub fn short_list(self) -> Option<Part> {
        match self {
            Self::Kotlin => Some(Part::Kotlin),
            Self::Panel => Some(Part::Panel),
            _ => None,
        }
    }

    /// Whether `test` runs alone in minutes, so the night can repeat it and look for the merge that broke
    /// it. The other sections start a whole stack or measure for long, and a step is no test.
    pub fn repeats(self, test: &TestId) -> bool {
        self.short_list().is_some() && !test.unit.starts_with(STEP)
    }

    pub fn name(self) -> &'static str {
        match self {
            Self::Kotlin => "kotlin",
            Self::Panel => "panel",
            Self::Rust => "rust",
            Self::JourneysBrowser => "journeys-browser",
            Self::JourneysGame => "journeys-game",
            Self::Desktop => "desktop",
            Self::Scale => "scale",
            Self::Full => "full",
        }
    }
}

/// What stands before the unit of a step that is no test, such as a lint.
const STEP: &str = "step ";

/// The step that generates the panel's sources from nothing and compares them with the kept ones. Only
/// the night runs it.
pub const KEPT_SOURCES: &str = "panel:kept-sources";

/// How a step that failed is named among the tests.
pub fn step_test(step: &str) -> TestId {
    TestId {
        unit: format!("{STEP}{step}"),
        name: "passes".to_owned(),
    }
}

/// Whether `test` is a step only the night runs, which `cargo xtask test --night` repeats.
pub fn is_only_of_the_night(test: &TestId) -> bool {
    *test == step_test(KEPT_SOURCES)
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Incident {
    /// `<night>/<n>`, which `cargo xtask test --night` takes.
    pub id: String,
    pub found: Date,
    pub section: Section,
    /// The commit the night ran on.
    pub commit: String,
    /// What the random searches of that night started from.
    pub seed: Option<String>,
    pub cause: Cause,
    /// The merge that brought it, or for [`Cause::Fix`] the one that repaired it.
    pub merge: Option<Merge>,
    /// The merges it can be when nothing could tell which.
    #[serde(default)]
    pub suspects: Vec<Merge>,
    /// How often it failed in how many runs, when that is not every time.
    pub runs: Option<(u32, u32)>,
    pub sightings: Vec<Sighting>,
    /// Whether a unit of the short list of that night was among those that saw it.
    pub listed: bool,
    pub fixed: Option<Fixed>,
    /// For [`Cause::Sometimes`]: the nights in a row on which it passed every run.
    #[serde(default)]
    pub clean_nights: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum Cause {
    /// A merge broke something that worked.
    Mistake,
    /// The test fails now and then, also on code that was good.
    Sometimes,
    /// Nobody saw it break, but its fix came with a test that fails on the code before it.
    Fix,
    /// It fails every time, and no merge since the last good night explains it.
    Unexplained,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Merge {
    pub commit: String,
    /// The pull request.
    pub number: Option<u32>,
    pub title: String,
}

impl std::fmt::Display for Merge {
    fn fmt(&self, out: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self.number {
            Some(number) => write!(out, "#{number}"),
            None => out.write_str(self.commit.get(..10).unwrap_or(&self.commit)),
        }
    }
}

/// One test that failed for it.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Sighting {
    pub test: TestId,
    pub millis: u64,
    pub message: String,
    /// Whether the test's own check failed, and not a time limit or something it started.
    pub own_check: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Fixed {
    pub on: Date,
    /// The units whose files changed between the break and the fix, so their passing says nothing.
    pub edited: BTreeSet<String>,
}

impl Incident {
    /// The tests that would have caught it, had they been on the list: none until that is certain.
    pub fn proven(&self) -> Vec<&Sighting> {
        let edited = match (self.cause, &self.fixed) {
            (Cause::Mistake, Some(fixed)) if !self.listed => Some(&fixed.edited),
            (Cause::Fix, _) => None,
            _ => return Vec::new(),
        };
        self.sightings
            .iter()
            .filter(|seen| {
                seen.own_check && edited.is_none_or(|edited| !edited.contains(&seen.test.unit))
            })
            .collect()
    }

    /// What broke it, so two reports of one break count once.
    pub fn origin(&self) -> &str {
        self.merge.as_ref().map_or(&self.id, |merge| &merge.commit)
    }
}

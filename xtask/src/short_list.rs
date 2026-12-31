//! The short list: the few tests that run after every merge, and before it those that a change touches,
//! chosen by fixed rules from what the nights measured. The night job alone writes it, so it changes for one reason only.
//!
//! [`rules`] reads the limits and core promises a person wrote, [`decide`] is the pure function from
//! those and the measured facts to the next list, and [`file`] is the list as it is committed.
//! [`coverage`] says which units a change touches.

pub mod coverage;
pub mod decide;
pub mod file;
pub mod lines;
pub mod rules;

use std::fmt;

use clap::ValueEnum;
use serde::{Deserialize, Serialize};

/// The parts of the code that have a short list, each with a budget of its own.
#[derive(
    Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, ValueEnum, Serialize, Deserialize,
)]
#[serde(rename_all = "kebab-case")]
pub enum Part {
    Kotlin,
    Panel,
}

impl Part {
    pub const ALL: [Self; 2] = [Self::Kotlin, Self::Panel];

    pub fn name(self) -> &'static str {
        match self {
            Self::Kotlin => "kotlin",
            Self::Panel => "panel",
        }
    }
}

impl fmt::Display for Part {
    fn fmt(&self, out: &mut fmt::Formatter<'_>) -> fmt::Result {
        out.write_str(self.name())
    }
}

/// One test: the unit that holds it and its name there, written `<unit> > <name>`. A unit is what a
/// list names and a runner takes: a Kotlin test class as `<gradle project> <class>`, or a panel test
/// file by its path.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(try_from = "String", into = "String")]
pub struct TestId {
    pub unit: String,
    pub name: String,
}

const SEPARATOR: &str = " > ";

impl TryFrom<String> for TestId {
    type Error = String;

    fn try_from(text: String) -> Result<Self, String> {
        let (unit, name) = text
            .split_once(SEPARATOR)
            .ok_or_else(|| format!("{text:?} is no test; write `<unit>{SEPARATOR}<name>`"))?;
        Ok(Self {
            unit: unit.to_owned(),
            name: name.to_owned(),
        })
    }
}

impl From<TestId> for String {
    fn from(test: TestId) -> Self {
        test.to_string()
    }
}

impl fmt::Display for TestId {
    fn fmt(&self, out: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(out, "{}{SEPARATOR}{}", self.unit, self.name)
    }
}

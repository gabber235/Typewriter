//! `harness/test-rules.toml`: what a person decides about the short list. Everything else follows from
//! it and the measured facts.

use std::collections::BTreeSet;
use std::fs;

use anyhow::{Context as _, Result, ensure};
use serde::Deserialize;

use super::{Part, TestId};
use crate::Context;

/// Relative to the repository root.
pub const RULES: &str = "harness/test-rules.toml";

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct TestRules {
    pub limits: Limits,
    #[serde(default)]
    pub core: Vec<Promise>,
    pub journeys: Journeys,
}

/// Seconds are of test time in one part, as if its tests ran one after another.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Limits {
    pub budget_seconds: u32,
    /// The most the core may take of the budget.
    pub core_seconds: u32,
    /// The most the earned places may take of the budget.
    pub earned_seconds: u32,
    pub core_test_seconds: u32,
    /// The longest test in a unit that gets its place by the rules rather than from a person.
    pub automatic_test_seconds: u32,
    pub earned_days: u32,
    /// How much better a newcomer must be than a unit already on the list, and how far a price must
    /// move before it counts, both in percent.
    pub better_by_percent: u32,
    /// A price is the median over this many nights.
    pub price_nights: usize,
    /// A unit that runs fewer lines nobody else runs adds next to nothing.
    pub least_new_lines: usize,
}

/// Something that must never break, and the tests that prove it.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Promise {
    pub part: Part,
    pub promise: String,
    /// Who is hurt when it breaks, and how.
    pub hurts: String,
    pub tests: Vec<TestId>,
}

/// The end to end journeys that run before a merge, by requirement.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Journeys {
    pub browser: Vec<String>,
    pub game: Vec<String>,
}

/// The most tests one promise may name: a promise that needs more is more than one promise.
const TESTS_PER_PROMISE: usize = 2;

impl TestRules {
    pub fn load(ctx: &Context) -> Result<Self> {
        let path = ctx.root.join(RULES);
        let text =
            fs::read_to_string(&path).with_context(|| format!("cannot read {}", path.display()))?;
        Self::parse(&text).with_context(|| format!("{RULES} is invalid"))
    }

    pub fn parse(text: &str) -> Result<Self> {
        let rules: Self = toml::from_str(text)?;
        let limits = &rules.limits;
        ensure!(
            limits.core_seconds + limits.earned_seconds <= limits.budget_seconds,
            "the core and the earned places together are larger than the budget"
        );
        ensure!(limits.price_nights > 0, "a price needs at least one night");
        for core in &rules.core {
            ensure!(
                (1..=TESTS_PER_PROMISE).contains(&core.tests.len()),
                "{:?} names {} tests; a promise has one or two",
                core.promise,
                core.tests.len()
            );
        }
        Ok(rules)
    }

    pub fn promises(&self, part: Part) -> impl Iterator<Item = &Promise> {
        self.core.iter().filter(move |core| core.part == part)
    }

    /// The tests a person named for `part`. They never go into quarantine.
    pub fn core_tests(&self, part: Part) -> BTreeSet<&TestId> {
        self.promises(part).flat_map(|core| &core.tests).collect()
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;

    /// Rules with the committed limits and `core` appended.
    pub fn with_core(core: &str) -> Result<TestRules> {
        TestRules::parse(&format!(
            "[limits]\nbudget_seconds = 240\ncore_seconds = 80\nearned_seconds = 60\n\
             core_test_seconds = 5\nautomatic_test_seconds = 2\nearned_days = 60\n\
             better_by_percent = 20\nprice_nights = 7\nleast_new_lines = 5\n\
             [journeys]\nbrowser = []\ngame = []\n{core}"
        ))
    }

    fn promise(tests: &str) -> String {
        format!("[[core]]\npart = \"kotlin\"\npromise = \"p\"\nhurts = \"h\"\ntests = [{tests}]\n")
    }

    #[test]
    fn a_promise_has_one_or_two_tests() {
        assert!(with_core(&promise("\":a A > t\"")).is_ok());
        for tests in ["", "\":a A > t\", \":a A > u\", \":a A > v\""] {
            assert!(with_core(&promise(tests)).is_err(), "{tests}");
        }
    }

    #[test]
    fn a_promise_names_a_test_and_not_only_its_unit() {
        let error = with_core(&promise("\":a A\"")).unwrap_err();
        assert!(
            format!("{error:#}").contains("<unit> > <name>"),
            "{error:#}"
        );
    }
}

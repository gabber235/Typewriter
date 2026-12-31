//! The tests that failed in this worktree and have not passed since. `cargo xtask ready` runs them again
//! whatever the change is, so a failure seen once is never forgotten.

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::PathBuf;

use anyhow::{Context as _, Result};

use crate::Context;
use crate::measured::Ran;
use crate::results::Quarantine;
use crate::short_list::{Part, TestId};

type Open = BTreeMap<Part, BTreeSet<TestId>>;

fn file(ctx: &Context) -> PathBuf {
    ctx.root.join(".xtask/open-failures.json")
}

fn load(ctx: &Context) -> Result<Open> {
    match fs::read_to_string(file(ctx)) {
        Ok(text) => serde_json::from_str(&text)
            .with_context(|| format!("{} is damaged; remove it", file(ctx).display())),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(Open::new()),
        Err(error) => Err(error).context("cannot read the open failures"),
    }
}

/// The units of `part` with an open failure.
pub fn units(ctx: &Context, part: Part) -> Result<BTreeSet<String>> {
    Ok(load(ctx)?
        .remove(&part)
        .into_iter()
        .flatten()
        .map(|test| test.unit)
        .collect())
}

/// Closes what `ran` ran and opens what failed there and the quarantine does not hold. A test of one
/// of those units that no longer ran is gone, so it closes too.
pub fn record(ctx: &Context, part: Part, ran: &[Ran], quarantine: &Quarantine) -> Result<()> {
    let mut open = load(ctx)?;
    let tests = open.entry(part).or_default();
    let before = tests.clone();
    let units: BTreeSet<&str> = ran.iter().map(|it| it.test.unit.as_str()).collect();
    tests.retain(|test| !units.contains(test.unit.as_str()));
    tests.extend(
        ran.iter()
            .filter(|it| it.failure.is_some() && !quarantine.holds(&it.test))
            .map(|it| it.test.clone()),
    );
    if *tests == before {
        return Ok(());
    }
    save(ctx, &open)
}

/// Opens `tests`, which failed on this change somewhere else.
pub fn open(ctx: &Context, part: Part, tests: &BTreeSet<TestId>) -> Result<()> {
    let mut open = load(ctx)?;
    open.entry(part).or_default().extend(tests.iter().cloned());
    save(ctx, &open)
}

fn save(ctx: &Context, open: &Open) -> Result<()> {
    let path = file(ctx);
    fs::create_dir_all(path.parent().unwrap_or(&ctx.root))?;
    let partial = path.with_extension(format!("{}.partial", std::process::id()));
    fs::write(&partial, serde_json::to_vec_pretty(open)?)?;
    fs::rename(&partial, &path).with_context(|| format!("cannot write {}", path.display()))
}

/// Forgets open failures in units of `part` that `exists` no longer knows.
pub fn forget_gone(ctx: &Context, part: Part, exists: impl Fn(&str) -> bool) -> Result<()> {
    let gone: Vec<Ran> = units(ctx, part)?
        .into_iter()
        .filter(|unit| !exists(unit))
        .map(|unit| Ran {
            test: TestId {
                unit,
                name: String::new(),
            },
            millis: 0,
            failure: None,
        })
        .collect();
    record(ctx, part, &gone, &Quarantine::default())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::measured::Broken;
    use crate::test_support::TempRoot;

    fn ran(unit: &str, name: &str, passed: bool) -> Ran {
        Ran {
            test: TestId {
                unit: unit.to_owned(),
                name: name.to_owned(),
            },
            millis: 1,
            failure: (!passed).then(|| Broken {
                message: "no".to_owned(),
                own_check: true,
            }),
        }
    }

    #[test]
    fn a_failure_stays_open_until_its_unit_runs_without_it() {
        let root = TempRoot::new();
        let record = |ran: &[Ran]| {
            record(&root.ctx, Part::Panel, ran, &Quarantine::default()).unwrap();
            units(&root.ctx, Part::Panel)
                .unwrap()
                .into_iter()
                .collect::<Vec<_>>()
        };
        assert_eq!(
            record(&[ran("a", "x", false), ran("b", "y", false)]),
            ["a", "b"]
        );
        assert_eq!(record(&[ran("c", "z", true)]), ["a", "b"]);
        assert_eq!(record(&[ran("a", "x", true)]), ["b"]);
        assert!(units(&root.ctx, Part::Kotlin).unwrap().is_empty());
        forget_gone(&root.ctx, Part::Panel, |unit| unit != "b").unwrap();
        assert!(units(&root.ctx, Part::Panel).unwrap().is_empty());
    }
}

//! Runs a test on the code of any commit, in a checkout beside this one, so the night can halve the merges
//! that may have broken it.

use std::cell::RefCell;
use std::collections::BTreeSet;
use std::fs::{self, File};
use std::path::PathBuf;

use anyhow::{Context as _, Result, bail};

use super::history;
use super::incident::{Merge, Section};
use super::judge::{Lab, Repository};
use crate::graph;
use crate::process::Group;
use crate::review::change::{self, git};
use crate::short_list::decide;
use crate::short_list::file::{SHORT_LIST, ShortList};
use crate::short_list::{Part, TestId};
use crate::unit_tests::{self, Cases, Request};
use crate::{CommandExt as _, Context, generate, ready};

pub struct Checkout<'a> {
    ctx: &'a Context,
    /// The checkout the commits are visited in, removed on drop.
    at: Context,
    log: File,
}

impl<'a> Checkout<'a> {
    pub fn new(ctx: &'a Context) -> Result<Self> {
        let folder = ctx.root.join(".xtask/night-checkout");
        let path = folder.display().to_string();
        // Left by a night that was stopped.
        if folder.exists() {
            git(ctx, &["worktree", "remove", "--force", &path]).run()?;
        }
        git(
            ctx,
            &["worktree", "add", "--quiet", "--detach", &path, "HEAD"],
        )
        .run()?;
        let logs = ctx.root.join(".xtask/logs");
        fs::create_dir_all(&logs)?;
        Ok(Self {
            ctx,
            at: ctx.at(folder),
            log: unit_tests::log(&logs.join("night-judge.log"))?,
        })
    }

    fn visit(&self, commit: &str) -> Result<()> {
        git(
            &self.at,
            &["checkout", "--quiet", "--force", "--detach", commit],
        )
        .run()
    }

    /// How often `test` failed in up to `times` runs of the checkout, counting only failures `counts`
    /// accepts. Stops after `enough` of them.
    fn count(
        &self,
        part: Part,
        test: &TestId,
        times: u32,
        enough: u32,
        counts: impl Fn(&crate::measured::Broken) -> bool,
    ) -> Result<Option<u32>> {
        if !ready::known_units(&self.at, part)?.contains(&test.unit) {
            return Ok(None);
        }
        generate::generate(&self.at, &graph::sources_of(part))?;
        let units = BTreeSet::from([test.unit.clone()]);
        let mut failed = 0;
        for _ in 0..times {
            let request = Request {
                part,
                units: &units,
                cases: Cases::Full,
                record: None,
                seed: None,
            };
            let report = unit_tests::run(&self.at, &request, &self.log, &|command| {
                Group::spawn(command)?.wait(None)
            })?;
            let Some(ran) = report.ran.iter().find(|it| it.test == *test) else {
                return match report.trouble {
                    // It ran the unit, which does not hold the test here.
                    _ if !report.ran.is_empty() => Ok(None),
                    trouble => bail!(trouble.unwrap_or_else(|| "nothing ran".to_owned())),
                };
            };
            failed += u32::from(ran.failure.as_ref().is_some_and(&counts));
            if failed == enough {
                break;
            }
        }
        Ok(Some(failed))
    }
}

impl Drop for Checkout<'_> {
    fn drop(&mut self) {
        let path = self.at.root.display().to_string();
        let removed = git(self.ctx, &["worktree", "remove", "--force", &path]).run();
        if let Err(error) = removed {
            eprintln!("the night's checkout is left behind: {error:#}");
        }
    }
}

impl Lab for Checkout<'_> {
    fn failures(
        &mut self,
        section: Section,
        test: &TestId,
        commit: &str,
        times: u32,
    ) -> Result<Option<u32>> {
        let part = section.short_list().context("it cannot be repeated")?;
        eprintln!("{times} times {test} on {commit}");
        self.visit(commit)?;
        self.count(part, test, times, times, |_| true)
    }

    fn ever_fails(
        &mut self,
        section: Section,
        test: &TestId,
        commit: &str,
        times: u32,
    ) -> Result<bool> {
        let part = section.short_list().context("it cannot be repeated")?;
        eprintln!("up to {times} times {test} on {commit}");
        self.visit(commit)?;
        let failed = self.count(part, test, times, 1, |_| true)?;
        Ok(failed.is_some_and(|failed| failed > 0))
    }

    fn failures_before_fix(
        &mut self,
        section: Section,
        test: &TestId,
        merge: &Merge,
    ) -> Result<u32> {
        let part = section.short_list().context("it cannot be repeated")?;
        eprintln!("{test} on the code before {merge}");
        let before = format!("{}^1", merge.commit);
        self.visit(&before)?;
        let changed = changed(self.ctx, &before, &merge.commit)?;
        let tests: Vec<&str> = changed
            .iter()
            .filter_map(|path| path.to_str())
            .filter(|path| is_test_source(path))
            // A file the fix removed is not there to take over.
            .filter(|path| exists_at(self.ctx, &merge.commit, path))
            .collect();
        git(&self.at, &["checkout", "--quiet", &merge.commit, "--"])
            .args(tests)
            .run()?;
        Ok(self
            .count(part, test, 1, 1, |broken| broken.own_check)?
            .unwrap_or(0))
    }
}

/// Whether `path` holds tests or what only tests use.
fn is_test_source(path: &str) -> bool {
    path.contains("/src/test/")
        || path.contains("/src/testFixtures/")
        || (path.starts_with("panel/") && path.contains("/test/"))
}

fn exists_at(ctx: &Context, commit: &str, path: &str) -> bool {
    git(ctx, &["cat-file", "-e", &format!("{commit}:{path}")])
        .output()
        .is_ok_and(|output| output.status.success())
}

fn changed(ctx: &Context, from: &str, to: &str) -> Result<Vec<PathBuf>> {
    Ok(git(ctx, &["diff", "--name-only", "--no-renames", from, to])
        .output_text()?
        .lines()
        .map(PathBuf::from)
        .collect())
}

/// The repository the night runs in. Its working tree is the night's commit.
pub struct Trunk<'a> {
    pub ctx: &'a Context,
    /// The list does not change while the night judges.
    pub listed: RefCell<Option<(String, BTreeSet<String>)>>,
}

impl Repository for Trunk<'_> {
    fn merges(&self, good: &str, bad: &str) -> Result<Vec<Merge>> {
        git(
            self.ctx,
            &[
                "rev-list",
                "--first-parent",
                "--reverse",
                &format!("{good}..{bad}"),
            ],
        )
        .output_text()?
        .lines()
        .map(|commit| history::merge(self.ctx, commit))
        .collect()
    }

    fn edited(&self, from: &str, to: &str) -> Result<BTreeSet<String>> {
        let mut units = BTreeSet::new();
        for path in changed(self.ctx, from, to)? {
            // A file that is gone holds no test of this night.
            if self.ctx.root.join(&path).is_file() {
                for part in Part::ALL {
                    units.extend(ready::units_in(self.ctx, part, &path)?);
                }
            }
        }
        Ok(units)
    }

    fn listed(&self, commit: &str) -> Result<BTreeSet<String>> {
        if let Some((known, units)) = &*self.listed.borrow()
            && known == commit
        {
            return Ok(units.clone());
        }
        let list = match change::file_at(self.ctx, commit, SHORT_LIST.as_ref())? {
            Some(text) => ShortList::parse(&text)?,
            None => ShortList::default(),
        };
        let units: BTreeSet<String> = Part::ALL
            .into_iter()
            .flat_map(|part| decide::units(list.places(part)))
            .map(str::to_owned)
            .collect();
        *self.listed.borrow_mut() = Some((commit.to_owned(), units.clone()));
        Ok(units)
    }
}

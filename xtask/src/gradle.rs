//! The Gradle projects of `services`: where each one lies and which test classes a file of it declares.

use std::collections::BTreeMap;
use std::fs;

use anyhow::{Context as _, Result, bail, ensure};

use crate::Context;

/// Each project's path (`:realm`) by its folder below `services` (`runtime/realm`).
pub struct Projects(BTreeMap<String, String>);

/// The included build, whose projects the settings of `services` do not name.
const IMPRINT: &str = "imprint/";

impl Projects {
    pub fn load(ctx: &Context) -> Result<Self> {
        let path = ctx.root.join("services/settings.gradle.kts");
        let settings =
            fs::read_to_string(&path).with_context(|| format!("cannot read {}", path.display()))?;
        Ok(Self(
            settings
                .lines()
                .filter_map(|line| {
                    let (name, rest) = line
                        .trim()
                        .strip_prefix("includeProject(\"")?
                        .split_once("\", \"")?;
                    Some((rest.trim_end_matches("\")").to_owned(), format!(":{name}")))
                })
                .collect(),
        ))
    }

    /// The path of the project in `folder`, relative to `services`.
    pub fn at(&self, folder: &str) -> Result<String> {
        if let Some(name) = folder.strip_prefix(IMPRINT) {
            return Ok(format!(":imprint:imprint-{name}"));
        }
        self.0
            .get(folder)
            .cloned()
            .with_context(|| format!("settings.gradle.kts includes no project at {folder}"))
    }
}

/// The folder of the project `file` tests, relative to `services`, or none when it is no unit test.
pub fn tested_folder(file: &str) -> Option<&str> {
    let (module, _) = file.strip_prefix("services/")?.split_once("/src/test/")?;
    file.ends_with(".kt").then_some(module)
}

/// The classes the test file `file` declares, which are its `val ... by testSuite`.
pub fn declared_suites(ctx: &Context, file: &str) -> Result<Vec<String>> {
    let source = fs::read_to_string(ctx.root.join(file))?;
    let package = source
        .lines()
        .find_map(|line| line.strip_prefix("package "))
        .map(str::trim);
    Ok(source
        .lines()
        .filter_map(|line| {
            let (name, value) = line.strip_prefix("val ")?.split_once(" by ")?;
            value.starts_with("testSuite").then(|| match package {
                Some(package) => format!("{package}.{name}"),
                None => name.to_owned(),
            })
        })
        .collect())
}

/// The project a Kotlin test file belongs to and the suites it declares.
pub fn suites(ctx: &Context, file: &str) -> Result<(String, Vec<String>)> {
    let Some(folder) = tested_folder(file) else {
        bail!("{file} is not in `src/test`; `cargo xtask e2e game --only <id>` runs a game test");
    };
    let project = Projects::load(ctx)?.at(folder)?;
    let suites = declared_suites(ctx, file)?;
    ensure!(
        !suites.is_empty(),
        "{file} declares no `val ... by testSuite`"
    );
    Ok((project, suites))
}

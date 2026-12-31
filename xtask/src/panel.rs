//! Analysis and test settings shared by the three panel packages.

use std::fs::File;
use std::io::Write as _;

use anyhow::Result;

use crate::{CommandExt as _, Context};

// Name each nested package explicitly so exclusions in the root options cannot hide it.
const PACKAGES: [&str; 3] = [".", "testkit", "widgetbook"];

/// One file can use only one process, so spare it the memory probe. An empty list
/// asks Flutter to discover every file in the package.
pub fn test_concurrency(files: &[&str]) -> String {
    let single = matches!(files, [file] if file.ends_with("_test.dart"));
    let capacity = if single {
        None
    } else {
        crate::lock::local_capacity()
    };
    format!("--concurrency={}", workers(capacity))
}

/// One per core of a GitHub runner. Fewer never pays: a run that has its turn also has the memory these take.
const FEWEST_WORKERS: u64 = 4;
/// The most that was measured to help. More would hold back the runs of other worktrees.
const MOST_WORKERS: u64 = 10;

fn workers(capacity: Option<(u64, u64)>) -> u64 {
    let Some((cores, available_mb)) = capacity else {
        return FEWEST_WORKERS;
    };
    // Allow 2 GiB for the shared compiler and 1 GiB per Flutter test process.
    let room = available_mb.saturating_sub(2 * 1024) / 1024;
    room.min(cores).clamp(FEWEST_WORKERS, MOST_WORKERS)
}

/// Flutter resolves the root package itself. The nested packages need their own package
/// configurations for the analyzer to apply their dependencies and lint rules.
pub fn analyze(ctx: &Context, log: &File) -> Result<()> {
    let [_, nested @ ..] = PACKAGES;
    for package in nested {
        writeln!(&*log, "$ cd panel/{package} && flutter pub get")?;
        ctx.tool(&format!("panel/{package}"), "flutter", &["pub", "get"])
            .log_output(Some(log))?
            .run()?;
    }
    writeln!(
        &*log,
        "$ cd panel && flutter analyze {}",
        PACKAGES.join(" ")
    )?;
    ctx.tool("panel", "flutter", &["analyze"])
        .args(PACKAGES)
        .log_output(Some(log))?
        .run()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::digest::{Listing, listed};

    #[test]
    fn panel_workers_follow_the_cores_and_memory_and_are_never_fewer_than_on_github() {
        assert_eq!(workers(Some((10, 20 * 1024))), 10);
        assert_eq!(workers(Some((10, 9 * 1024))), 7);
        assert_eq!(workers(Some((16, 60 * 1024))), 10);
        assert_eq!(workers(Some((4, 20 * 1024))), 4);
        // A busy machine is when a slower run hurts most.
        assert_eq!(workers(Some((10, 5 * 1024))), 4);
        assert_eq!(workers(None), 4);
    }

    #[test]
    fn the_analysis_targets_every_package_of_the_panel() {
        let packages: Vec<String> = listed(&Context::new(), &["panel"], Listing::Inputs)
            .unwrap()
            .into_iter()
            .filter(|file| file.ends_with("/pubspec.yaml"))
            .collect();
        let mut targets = PACKAGES.map(|package| match package {
            "." => "panel/pubspec.yaml".to_owned(),
            nested => format!("panel/{nested}/pubspec.yaml"),
        });
        targets.sort();
        assert_eq!(targets.as_slice(), packages);
    }
}

//! Analyze the three panel packages in one Flutter process.

use std::fs::File;
use std::io::Write as _;

use anyhow::Result;

use crate::{CommandExt as _, Context};

pub const DESCRIBE: &str = "flutter pub get in panel/testkit and panel/widgetbook; cd panel && \
                            flutter analyze . testkit widgetbook";

// Name each nested package explicitly so exclusions in the root options cannot hide it.
const PACKAGES: [&str; 3] = [".", "testkit", "widgetbook"];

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

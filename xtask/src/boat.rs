//! `cargo xtask check <area>... --on-boat`: the same check on a Linux sandbox instead of in this
//! machine's line. `tools/boat-check` sends the working tree and runs xtask there; the results it
//! prints count here for the files they name, so `cargo xtask status` knows them.

use std::io::{BufRead as _, BufReader, Read};
use std::process::Stdio;

use anyhow::{Context as _, Result, bail, ensure};

use crate::graph::{Area, Step};
use crate::process::{self, Group};
use crate::proof::{Inputs, Proof, Proofs};
use crate::review::change;
use crate::{Context, generate};

const HELPER: &str = "tools/boat-check";
const RAN_IN: &str = "Boat";

pub fn check(
    ctx: &Context,
    areas: &[Area],
    steps: &[&Step],
    include_untracked: bool,
) -> Result<()> {
    ensure!(!areas.is_empty(), "name the areas to check on Boat");
    let Some(proofs) = Proofs::of(ctx) else {
        bail!("CI has runners of its own");
    };
    process::install_interrupt_handler();
    let mut helper = ctx.tool(".", HELPER, &[]);
    // The project rules there then judge the same change as a run here would.
    helper.env("XTASK_BASE", change::base(ctx, None)?);
    if include_untracked {
        helper.arg("--include-untracked");
    }
    helper
        .args(areas.iter().map(|area| area.name()))
        .stdin(Stdio::null())
        .stdout(Stdio::piped());
    let mut group = Group::spawn(&mut helper).with_context(|| format!("cannot start {HELPER}"))?;
    let output = group
        .child()
        .stdout
        .take()
        .context("the helper has no output")?;
    // Read beside the wait, so an interrupt still stops the helper.
    let reader = std::thread::spawn(move || receive(output, &proofs).map(|()| proofs));
    let status = group.wait(None)?;
    let proofs = reader
        .join()
        .map_err(|_| anyhow::anyhow!("reading the helper's output panicked"))??;
    ensure!(
        status.success(),
        "the check on Boat failed: {HELPER} exited with {status}"
    );
    let unproven = unproven(ctx, steps, &proofs)?;
    ensure!(
        unproven.is_empty(),
        "it passed on Boat, but not with the files as they are here now: {}. They changed after the \
         upload, or generated sources here are stale",
        unproven.join(", ")
    );
    Ok(())
}

/// Prints the helper's output and keeps the results in it.
fn receive(output: impl Read, proofs: &Proofs) -> Result<()> {
    for line in BufReader::new(output).split(b'\n') {
        let line = line?;
        let line = String::from_utf8_lossy(&line);
        match Proof::received(&line) {
            Some(proof) => proofs.save(&Proof {
                ran_in: RAN_IN.to_owned(),
                ..proof
            })?,
            None => println!("{line}"),
        }
    }
    Ok(())
}

/// The names of the `steps` without a passing result for the files as they are now.
fn unproven(ctx: &Context, steps: &[&Step], proofs: &Proofs) -> Result<Vec<&'static str>> {
    let mut unproven = Vec::new();
    for step in steps {
        let proven = generate::is_up_to_date(ctx, step.generates)?
            && proofs
                .find(step.name, &Inputs::of(ctx, step)?.fingerprint())
                .is_some_and(|proof| proof.passed);
        if !proven {
            unproven.push(step.name);
        }
    }
    Ok(unproven)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_support::{TempRoot, shell};

    #[test]
    fn a_result_from_boat_counts_only_for_the_files_it_names() {
        let mut root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        root.write(".gitignore", "/shared\n");
        root.write("xtask/src/main.rs", "a");
        root.ctx.shared = Some(root.path("shared"));
        let proofs = Proofs::of(&root.ctx).unwrap();
        let step = shell("xtask:test", "true");
        let proof = Proof {
            step: step.name.to_owned(),
            fingerprint: Inputs::of(&root.ctx, &step).unwrap().fingerprint(),
            passed: true,
            finished_at_secs: 1,
            took_millis: 1,
            ran_in: "elsewhere".to_owned(),
            log: None,
        };
        let output = format!("xtask:test ok\n{}\n", proof.emitted().unwrap());
        assert_eq!(
            unproven(&root.ctx, &[&step], &proofs).unwrap(),
            ["xtask:test"]
        );

        receive(output.as_bytes(), &proofs).unwrap();
        assert!(unproven(&root.ctx, &[&step], &proofs).unwrap().is_empty());

        root.write("xtask/src/main.rs", "b");
        assert_eq!(
            unproven(&root.ctx, &[&step], &proofs).unwrap(),
            ["xtask:test"]
        );
    }
}

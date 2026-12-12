//! `cargo xtask evidence stage`: the one public projection of a results folder. Actions artifacts
//! of this public repository are downloadable, so the full tier uploads only what this writes to
//! [`PUBLIC`]: each `TestRun` with only its published artifacts ([`ArtifactKind::published`]: clips
//! and the frames an attempt captured, whatever its outcome), their files with a clip's preview,
//! and the pool and Paper logs of a game run that did not pass, a demo run's included
//! ([`results::public_log`]). Nothing is written while any public text holds a known secret or any
//! run lists a file missing on disk.

use std::fs;
use std::path::{Path, PathBuf};

use anyhow::{Context as _, Result, bail};

use super::RESULTS;
use crate::Context;
use crate::results::{self, Outcome, TestRun};
use crate::skirout::base::harness::v1::test_run::ArtifactKind;

/// Where the public projection is written, relative to the repository root.
pub const PUBLIC: &str = ".xtask/public";
/// Environment variables whose values must never appear in staged text or files. Secrets resolved
/// through `crate::secrets` never enter the environment.
const SECRETS: [&str; 3] = ["GH_TOKEN", "GITHUB_TOKEN", "OP_SERVICE_ACCOUNT_TOKEN"];

/// `cargo xtask evidence stage`: stages the results folder.
pub fn stage(ctx: &Context) -> Result<()> {
    let runs = staged(&ctx.root, Path::new(RESULTS), &known_secrets())?;
    println!("staged {} runs into {PUBLIC}", runs.len());
    Ok(())
}

/// Stages `results` (relative to `root`) into [`PUBLIC`] and returns the staged runs, read back
/// from there.
fn staged(root: &Path, results: &Path, secrets: &[String]) -> Result<Vec<(PathBuf, TestRun)>> {
    let public = root.join(PUBLIC);
    stage_into(&root.join(results), &public, secrets)?;
    results::read_all(&public)
}

/// Replaces `public` with the projection of `results`. A refusal leaves `public` absent, so an
/// upload after it finds nothing.
fn stage_into(results: &Path, public: &Path, secrets: &[String]) -> Result<()> {
    if public.exists() {
        fs::remove_dir_all(public).with_context(|| format!("cannot clear {}", public.display()))?;
    }
    // Each projected run with its path below `public`, and each file with its source and its path
    // below `public`.
    let mut runs = Vec::new();
    let mut files = Vec::new();
    for (path, mut run) in results::read_all(results)? {
        let at = path.strip_prefix(results)?.to_path_buf();
        let folder = path.parent().context("a run file without a folder")?;
        for attempt in run
            .cases
            .iter_mut()
            .flat_map(|case| case.attempts.iter_mut())
        {
            attempt
                .artifacts
                .retain(|artifact| artifact.kind.published());
        }
        // Before anything is written: a run that lists a file it never wrote is a fault.
        for case in &run.cases {
            for (file, _) in results::artifacts(case) {
                let source = folder.join(file);
                if !source.exists() {
                    bail!("{}: {} is listed but missing", case.id, source.display());
                }
            }
        }
        let below = at.parent().unwrap_or(Path::new(""));
        for file in published_files(folder, &run) {
            files.push((folder.join(&file), below.join(&file).display().to_string()));
        }
        // A run that did not pass shows where it stopped through its pool and Paper logs.
        if !run.logs.is_empty() && !passed(&run) {
            let logs = Path::new(&run.logs);
            for entry in fs::read_dir(folder.join(logs)).into_iter().flatten() {
                let name = entry?.file_name();
                if name.to_str().is_some_and(results::public_log) {
                    let log = logs.join(&name);
                    files.push((folder.join(&log), below.join(&log).display().to_string()));
                }
            }
        }
        runs.push((at, run));
    }
    let texts: Vec<String> = runs
        .iter()
        .map(|(_, run)| TestRun::serializer().to_json(run, skir_client::JsonFlavor::Readable))
        .collect();
    // Before anything is written: the run texts and every text file.
    scrub(&texts.join("\n"), &files, secrets)?;
    for ((at, _), text) in runs.iter().zip(&texts) {
        write_file(&public.join(at), text.as_bytes())?;
    }
    for (source, at) in &files {
        let target = public.join(at);
        create_parent(&target)?;
        fs::copy(source, &target)
            .with_context(|| format!("cannot copy {} to {}", source.display(), target.display()))?;
    }
    Ok(())
}

/// The files of `run`'s artifacts relative to its `folder` (each attempt's folder joined by
/// `results::artifacts`), each clip followed by its [`preview`] when the recorder wrote one.
fn published_files(folder: &Path, run: &TestRun) -> Vec<PathBuf> {
    let mut files = Vec::new();
    for (path, artifact) in run.cases.iter().flat_map(results::artifacts) {
        let companion = (artifact.kind == ArtifactKind::Clip).then(|| preview(&path));
        files.push(path);
        files.extend(companion.filter(|it| folder.join(it).exists()));
    }
    files
}

/// Whether `run` ran to its end and every attempt of every case passed.
fn passed(run: &TestRun) -> bool {
    results::run_trouble(run).is_none()
        && run
            .cases
            .iter()
            .flat_map(|case| &case.attempts)
            .all(|attempt| attempt.outcome == Outcome::Passed)
}

/// The still image the recorder writes beside `clip`.
fn preview(clip: &Path) -> PathBuf {
    clip.with_extension("webp")
}

/// The values of [`SECRETS`] that are set, and each long line of them, so a log that printed
/// part of a key is caught too.
fn known_secrets() -> Vec<String> {
    let mut secrets = Vec::new();
    for value in SECRETS.iter().filter_map(|name| std::env::var(name).ok()) {
        let value = value.trim().to_string();
        if value.len() < 8 {
            continue;
        }
        secrets.extend(
            value
                .lines()
                .map(str::trim)
                .filter(|line| line.len() >= 16 && !line.starts_with("-----"))
                .map(String::from),
        );
        secrets.push(value);
    }
    secrets
}

/// Refuses when `text` or a text file of `media` contains a secret.
fn scrub(text: &str, media: &[(PathBuf, String)], secrets: &[String]) -> Result<()> {
    let leaked = |bytes: &[u8]| {
        secrets.iter().any(|secret| {
            bytes
                .windows(secret.len())
                .any(|window| window == secret.as_bytes())
        })
    };
    if leaked(text.as_bytes()) {
        bail!("a run contains a secret; nothing leaves the runner");
    }
    // Recordings and screenshots are pixels; logs and other text are what can carry a secret.
    let pixels = |path: &Path| {
        path.extension().is_some_and(|extension| {
            ["mp4", "webp", "png"]
                .iter()
                .any(|pixel| extension == *pixel)
        })
    };
    for (source, _) in media.iter().filter(|(source, _)| !pixels(source)) {
        let bytes =
            fs::read(source).with_context(|| format!("cannot read {}", source.display()))?;
        if leaked(&bytes) {
            bail!(
                "{} contains a secret; nothing leaves the runner",
                source.display()
            );
        }
    }
    Ok(())
}

fn write_file(path: &Path, bytes: &[u8]) -> Result<()> {
    create_parent(path)?;
    fs::write(path, bytes).with_context(|| format!("cannot write {}", path.display()))
}

fn create_parent(path: &Path) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)
            .with_context(|| format!("cannot create {}", parent.display()))?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_support::{
        TempRoot, failed, failed_attempt, files_below, raw_failed_run, raw_game_run, run_of,
    };

    const SECRET: &str = "ghp_0123456789abcdefghij";

    #[test]
    fn a_failed_run_stages_only_its_clips_screenshots_and_run() {
        let root = TempRoot::new();
        raw_failed_run(&root, "results/panel");

        let runs = staged(&root.path(""), Path::new("results"), &[]).unwrap();

        assert_eq!(
            files_below(&root.path(PUBLIC)),
            [
                "panel/attempts/1/clips/conn.mp4",
                "panel/attempts/1/clips/conn.webp",
                "panel/attempts/1/screenshots/CONN-1/failure.png",
                "panel/test_run.json",
            ]
        );
        let kinds: Vec<ArtifactKind> = runs[0].1.cases[0].attempts[0]
            .artifacts
            .iter()
            .map(|artifact| artifact.kind.clone())
            .collect();
        assert_eq!(kinds, [ArtifactKind::Clip, ArtifactKind::Screenshot]);
    }

    #[test]
    fn a_demo_run_publishes_its_clips_beside_the_run_it_demonstrates() {
        let root = TempRoot::new();
        root.write("results/game-demos/PROBE-1/demo/clips/gv-1.mp4", "clip");
        let mut demo = crate::test_support::passed_attempt((0, 1));
        demo.folder = "PROBE-1/demo".to_owned();
        demo.artifacts = vec![results::Artifact {
            kind: ArtifactKind::Clip,
            path: "clips/gv-1.mp4".to_owned(),
            _unrecognized: None,
        }];
        let verdict = run_of("PROBE-1", vec![crate::test_support::passed_attempt((0, 1))]);
        results::write(&verdict, &root.path("results/game/test_run.json")).unwrap();
        results::write(
            &run_of("PROBE-1", vec![demo]),
            &root.path("results/game-demos/test_run.json"),
        )
        .unwrap();

        staged(&root.path(""), Path::new("results"), &[]).unwrap();

        assert_eq!(
            files_below(&root.path(PUBLIC)),
            [
                "game-demos/PROBE-1/demo/clips/gv-1.mp4",
                "game-demos/test_run.json",
                "game/test_run.json"
            ]
        );
    }

    #[test]
    fn a_failed_attempt_publishes_the_frames_the_run_names_and_no_other_file() {
        let root = TempRoot::new();
        let folder = "results/game/FRAME-1-a-night-floor/attempt-1";
        for file in ["night.png", "hotbar.png", "stray.png"] {
            root.write(&format!("{folder}/{file}"), "bytes");
        }
        let mut attempt = failed_attempt(
            (0, 1),
            &[
                (ArtifactKind::Screenshot, "night.png"),
                (ArtifactKind::Screenshot, "hotbar.png"),
            ],
        );
        attempt.folder = "FRAME-1-a-night-floor/attempt-1".to_owned();
        let run = run_of("FRAME-1 a night floor", vec![attempt]);
        results::write(&run, &root.path("results/game/test_run.json")).unwrap();

        staged(&root.path(""), Path::new("results"), &[]).unwrap();

        assert_eq!(
            files_below(&root.path(PUBLIC)),
            [
                "game/FRAME-1-a-night-floor/attempt-1/hotbar.png",
                "game/FRAME-1-a-night-floor/attempt-1/night.png",
                "game/test_run.json",
            ]
        );
    }

    #[test]
    fn a_passed_attempt_publishes_its_captured_frames() {
        let root = TempRoot::new();
        root.write(
            "results/game/FRAME-1-a-night-floor/attempt-1/night.png",
            "bytes",
        );
        let mut attempt = failed_attempt((0, 1), &[(ArtifactKind::Screenshot, "night.png")]);
        attempt.outcome = Outcome::Passed;
        attempt.folder = "FRAME-1-a-night-floor/attempt-1".to_owned();
        let run = run_of("FRAME-1 a night floor", vec![attempt]);
        results::write(&run, &root.path("results/game/test_run.json")).unwrap();

        staged(&root.path(""), Path::new("results"), &[]).unwrap();

        assert_eq!(
            files_below(&root.path(PUBLIC)),
            [
                "game/FRAME-1-a-night-floor/attempt-1/night.png",
                "game/test_run.json"
            ]
        );
    }

    /// What a game run that did not pass publishes from its logs folder, beside its run file.
    const PUBLIC_GAME_LOGS: [&str; 4] = [
        "game/logs/1/paper-a2.log",
        "game/logs/1/paper.log",
        "game/logs/1/pool.log",
        "game/test_run.json",
    ];

    #[test]
    fn a_game_run_that_could_not_run_publishes_its_pool_and_paper_logs_but_no_client_log() {
        let mut run = run_of("PROBE-1", vec![]);
        run.end = results::RunEnd::CouldNotRun("the game was not ready within 300 s".to_owned());

        let root = TempRoot::new();
        raw_game_run(&root, "results/game", run);

        staged(&root.path(""), Path::new("results"), &[]).unwrap();

        assert_eq!(files_below(&root.path(PUBLIC)), PUBLIC_GAME_LOGS);
    }

    #[test]
    fn a_game_run_whose_attempt_failed_publishes_its_pool_and_paper_logs() {
        let run = run_of("PROBE-1", vec![failed_attempt((0, 1), &[])]);

        let root = TempRoot::new();
        raw_game_run(&root, "results/game", run);

        staged(&root.path(""), Path::new("results"), &[]).unwrap();

        assert_eq!(files_below(&root.path(PUBLIC)), PUBLIC_GAME_LOGS);
    }

    #[test]
    fn a_demo_run_whose_demo_failed_publishes_its_pool_and_paper_logs_though_it_never_gates() {
        let mut run = run_of("PROBE-1", vec![failed_attempt((2, 3), &[])]);
        run.evidence_only = true;

        let root = TempRoot::new();
        raw_game_run(&root, "results/game-demos", run);

        staged(&root.path(""), Path::new("results"), &[]).unwrap();

        assert_eq!(
            files_below(&root.path(PUBLIC)),
            PUBLIC_GAME_LOGS.map(|file| file.replacen("game/", "game-demos/", 1))
        );
    }

    #[test]
    fn a_game_run_whose_cases_all_passed_keeps_its_logs_on_the_machine() {
        let run = run_of("PROBE-1", vec![crate::test_support::passed_attempt((0, 1))]);

        let root = TempRoot::new();
        raw_game_run(&root, "results/game", run);

        staged(&root.path(""), Path::new("results"), &[]).unwrap();

        assert_eq!(files_below(&root.path(PUBLIC)), ["game/test_run.json"]);
    }

    #[test]
    fn a_game_run_whose_paper_log_holds_a_known_secret_is_not_staged() {
        let root = TempRoot::new();
        root.write("results/game/logs/1/pool.log", "log");
        root.write(
            "results/game/logs/1/paper.log",
            &format!("[Server thread/INFO]: token {SECRET}"),
        );
        let mut run = run_of("PROBE-1", vec![failed_attempt((0, 1), &[])]);
        run.logs = "logs/1".to_owned();
        results::write(&run, &root.path("results/game/test_run.json")).unwrap();

        let error = staged(&root.path(""), Path::new("results"), &[SECRET.to_owned()]).unwrap_err();

        assert!(
            error.to_string().contains("paper.log contains a secret"),
            "{error}"
        );
        assert!(!root.path(PUBLIC).exists());
    }

    #[test]
    fn a_run_whose_failure_message_holds_a_known_secret_is_not_staged() {
        let root = TempRoot::new();
        let mut run = run_of("[CONN-1] Reconnects", vec![failed_attempt((0, 1), &[])]);
        run.cases[0].attempts[0].outcome = failed(&format!("authorization: {SECRET}"));
        results::write(&run, &root.path("results/panel/test_run.json")).unwrap();

        let error = staged(&root.path(""), Path::new("results"), &[SECRET.to_owned()]).unwrap_err();

        assert!(error.to_string().contains("contains a secret"), "{error}");
        assert!(!root.path(PUBLIC).exists());
    }

    #[test]
    fn a_run_listing_a_screenshot_missing_on_disk_is_not_staged() {
        let root = TempRoot::new();
        raw_failed_run(&root, "results/panel");
        fs::remove_file(root.path("results/panel/attempts/1/screenshots/CONN-1/failure.png"))
            .unwrap();

        let error = staged(&root.path(""), Path::new("results"), &[]).unwrap_err();

        assert!(
            error.to_string().contains("screenshots/CONN-1/failure.png"),
            "{error}"
        );
        assert!(!root.path(PUBLIC).exists());
    }

    #[test]
    fn a_crashed_suite_without_a_run_file_stages_nothing() {
        let root = TempRoot::new();
        root.write("results/panel/attempts/1/drive.log", "build failed");
        root.write("results/panel/attempts/1/run.mp4", "video");

        assert!(
            staged(&root.path(""), Path::new("results"), &[])
                .unwrap()
                .is_empty()
        );
        assert!(files_below(&root.path(PUBLIC)).is_empty());
    }
}

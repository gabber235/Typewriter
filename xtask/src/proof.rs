//! What is proven about the code: each step's last result for an exact state of the files it reads.
//! The results live outside the worktrees, so a result outlives the terminal that showed it, holds for
//! every worktree with the same files, and can be asked for again (`cargo xtask status`).

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use anyhow::{Context as _, Result, bail, ensure};
use serde::{Deserialize, Serialize};
use sha2::{Digest as _, Sha256};

use crate::graph::Step;
use crate::review::change::{self, git};
use crate::{CommandExt as _, Context, generate};

/// How long a result is kept. Older ones say little: the machine around them changed too.
const KEPT: Duration = Duration::from_secs(14 * 24 * 60 * 60);

/// Marks a line of `check --emit-proofs`, which another machine reads.
const EMITTED: &str = "xtask-proof ";

/// The contents of every file a step reads, by root relative path, as Git object names.
#[derive(Debug, PartialEq, Eq)]
pub struct Inputs(BTreeMap<String, String>);

impl Inputs {
    /// What `step` reads now: the files of its area, the generated sources and, for the project
    /// rules, the commit they compare with. A commit does not change it, since it moves no file.
    pub fn of(ctx: &Context, step: &Step) -> Result<Self> {
        Self::against(ctx, step, None)
    }

    /// [`Self::of`], where the project rules compare with `base` instead of the base a run finds.
    pub fn against(ctx: &Context, step: &Step, base: Option<&str>) -> Result<Self> {
        let mut files = BTreeMap::new();
        let index = git(ctx, &["ls-files", "-z", "--stage"]).output_text()?;
        for entry in index.split('\0').filter(|entry| !entry.is_empty()) {
            let Some((object, path)) = entry
                .split_once('\t')
                .and_then(|(meta, path)| Some((meta.split(' ').nth(1)?, path)))
            else {
                bail!("git ls-files printed {entry:?}");
            };
            if step.reads_file(path) {
                files.insert(path.to_owned(), object.to_owned());
            }
        }
        // The index names what was staged. The files on disk decide, so those that differ are hashed.
        let mut loose: BTreeSet<String> = BTreeSet::new();
        for args in [
            ["diff-files", "-z", "--name-only"].as_slice(),
            ["ls-files", "-z", "--others", "--exclude-standard"].as_slice(),
        ] {
            let paths = git(ctx, args).output_text()?;
            loose.extend(
                paths
                    .split('\0')
                    .filter(|path| !path.is_empty() && step.reads_file(path))
                    .map(str::to_owned),
            );
        }
        if !step.generates.is_empty() {
            loose.extend(generate::outputs(ctx, step.generates)?);
        }
        for path in &loose {
            files.remove(path);
        }
        loose.retain(|path| ctx.root.join(path).is_file());
        files.extend(hash(ctx, loose)?);
        if step.compares_with_base() {
            files.insert("the base commit".to_owned(), change::base(ctx, base)?);
        }
        Ok(Self(files))
    }

    pub fn fingerprint(&self) -> String {
        let mut digest = Sha256::new();
        for (path, object) in &self.0 {
            digest.update(path.as_bytes());
            digest.update([0]);
            digest.update(object.as_bytes());
            digest.update([0]);
        }
        digest
            .finalize()
            .iter()
            .map(|byte| format!("{byte:02x}"))
            .collect()
    }

    /// The paths whose contents differ between the two.
    pub fn changed_since<'a>(&'a self, before: &'a Self) -> Vec<&'a str> {
        let paths: BTreeSet<&String> = self.0.keys().chain(before.0.keys()).collect();
        paths
            .into_iter()
            .filter(|path| self.0.get(*path) != before.0.get(*path))
            .map(String::as_str)
            .collect()
    }
}

/// The Git object name of each file on disk, without storing it.
fn hash(ctx: &Context, paths: BTreeSet<String>) -> Result<Vec<(String, String)>> {
    if paths.is_empty() {
        return Ok(Vec::new());
    }
    let mut child = git(ctx, &["hash-object", "--stdin-paths"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .context("cannot start git hash-object")?;
    let mut stdin = child.stdin.take().context("git hash-object has no stdin")?;
    let input: String = paths.iter().map(|path| format!("{path}\n")).collect();
    let writer = std::thread::spawn(move || stdin.write_all(input.as_bytes()));
    let output = child.wait_with_output()?;
    // A path it cannot read ends it early, which its exit status says better than a broken pipe.
    let written = writer.join();
    ensure!(
        output.status.success(),
        "git hash-object exited with {}",
        output.status
    );
    written.map_err(|_| anyhow::anyhow!("the git hash-object writer panicked"))??;
    let objects = String::from_utf8(output.stdout)?;
    let objects: Vec<&str> = objects.lines().collect();
    ensure!(
        objects.len() == paths.len(),
        "git hash-object named {} of {} files",
        objects.len(),
        paths.len()
    );
    Ok(paths
        .into_iter()
        .zip(objects.into_iter().map(str::to_owned))
        .collect())
}

/// The result of one step for one state of its inputs.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Proof {
    pub step: String,
    pub fingerprint: String,
    pub passed: bool,
    pub finished_at_secs: u64,
    pub took_millis: u64,
    /// The name of the worktree or machine it ran in.
    pub ran_in: String,
    /// The output of the run, kept apart from the next run's.
    pub log: Option<PathBuf>,
}

impl Proof {
    /// `12 min ago in t3-fb26439a`.
    pub fn when(&self) -> String {
        let minutes = now_secs().saturating_sub(self.finished_at_secs) / 60;
        let age = match minutes {
            0 => "just now".to_owned(),
            1..=119 => format!("{minutes} min ago"),
            _ => format!("{} h ago", minutes / 60),
        };
        format!("{age} in {}", self.ran_in)
    }

    /// The line `check --emit-proofs` prints for it.
    pub fn emitted(&self) -> Result<String> {
        Ok(format!("{EMITTED}{}", serde_json::to_string(self)?))
    }

    /// The proof on a line another machine printed. Its log stayed there.
    pub fn received(line: &str) -> Option<Self> {
        let proof: Self = serde_json::from_str(line.strip_prefix(EMITTED)?).ok()?;
        let named = |text: &str| {
            !text.is_empty()
                && text
                    .bytes()
                    .all(|byte| byte.is_ascii_alphanumeric() || b":-".contains(&byte))
        };
        // Both become file names.
        (named(&proof.step) && named(&proof.fingerprint)).then_some(Self { log: None, ..proof })
    }
}

pub fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |since| since.as_secs())
}

/// The results this machine keeps.
pub struct Proofs {
    folder: PathBuf,
}

impl Proofs {
    /// None where nothing is shared, so every step runs and none is recorded.
    pub fn of(ctx: &Context) -> Option<Self> {
        let folder = ctx.shared.as_ref()?.join("proofs");
        Some(Self { folder })
    }

    pub fn find(&self, step: &str, fingerprint: &str) -> Option<Proof> {
        let text = fs::read_to_string(self.file(step, fingerprint)).ok()?;
        serde_json::from_str(&text).ok()
    }

    /// Keeps `proof` as the last result for its inputs and forgets the step's old ones. It appears by
    /// a rename, so a reader never sees half of one.
    pub fn save(&self, proof: &Proof) -> Result<()> {
        let file = self.file(&proof.step, &proof.fingerprint);
        let folder = file.parent().unwrap_or(&self.folder);
        fs::create_dir_all(folder)
            .with_context(|| format!("cannot create {}", folder.display()))?;
        let partial = file.with_extension(format!("{}.partial", std::process::id()));
        fs::write(&partial, serde_json::to_vec(proof)?)
            .and_then(|()| fs::rename(&partial, &file))
            .with_context(|| format!("cannot write {}", file.display()))?;
        for entry in fs::read_dir(folder)?.flatten() {
            let old = entry
                .metadata()
                .and_then(|entry| entry.modified())
                .is_ok_and(|at| at.elapsed().is_ok_and(|age| age > KEPT));
            if old {
                let _ = fs::remove_file(entry.path());
            }
        }
        Ok(())
    }

    fn file(&self, step: &str, fingerprint: &str) -> PathBuf {
        self.folder
            .join(step.replace(':', "-"))
            .join(format!("{fingerprint}.json"))
    }
}

/// The name of the worktree at `root`, for a reader to find it.
pub fn worktree_name(root: &Path) -> String {
    root.file_name().map_or_else(
        || root.display().to_string(),
        |name| name.to_string_lossy().into_owned(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::graph::Area;
    use crate::test_support::{TempRoot, shell};

    fn repository() -> TempRoot {
        let root = TempRoot::new();
        root.git(&["init", "--quiet", "--initial-branch=work"]);
        root.write("panel/lib/a.dart", "a");
        root.write("services/a.kt", "a");
        root.write("panel/README.md", "a");
        root.git(&["add", "."]);
        root.commit("feat: start");
        root
    }

    fn panel() -> Step {
        Step {
            area: Area::Panel,
            ..shell("panel:test", "true")
        }
    }

    fn fingerprint(root: &TempRoot) -> String {
        Inputs::of(&root.ctx, &panel()).unwrap().fingerprint()
    }

    #[test]
    fn a_result_holds_until_a_file_the_step_reads_changes() {
        let root = repository();
        let before = fingerprint(&root);

        root.write("services/a.kt", "b");
        root.write("panel/README.md", "b");
        assert_eq!(fingerprint(&root), before);

        root.write("panel/lib/a.dart", "b");
        let edited = fingerprint(&root);
        assert_ne!(edited, before);

        root.write("panel/lib/a.dart", "a");
        assert_eq!(fingerprint(&root), before);
    }

    #[test]
    fn a_new_file_a_deleted_file_and_a_harness_change_each_end_a_result() {
        let root = repository();
        let mut seen = vec![fingerprint(&root)];
        for change in [
            |root: &TempRoot| root.write("panel/lib/new.dart", "a"),
            |root: &TempRoot| fs::remove_file(root.path("panel/lib/a.dart")).unwrap(),
            |root: &TempRoot| root.write("xtask/src/main.rs", "a"),
        ] {
            change(&root);
            let now = fingerprint(&root);
            assert!(!seen.contains(&now));
            seen.push(now);
        }
    }

    #[test]
    fn staging_and_committing_keep_a_result() {
        let root = repository();
        root.write("panel/lib/a.dart", "b");
        root.write("panel/lib/new.dart", "a");
        let before = fingerprint(&root);
        root.git(&["add", "."]);
        assert_eq!(fingerprint(&root), before);
        root.git(&["commit", "--quiet", "-m", "feat: more"]);
        assert_eq!(fingerprint(&root), before);
    }

    #[test]
    fn two_states_name_the_files_between_them() {
        let root = repository();
        let before = Inputs::of(&root.ctx, &panel()).unwrap();
        root.write("panel/lib/a.dart", "b");
        root.write("panel/lib/new.dart", "a");
        let after = Inputs::of(&root.ctx, &panel()).unwrap();
        assert_eq!(
            after.changed_since(&before),
            ["panel/lib/a.dart", "panel/lib/new.dart"]
        );
    }

    fn proof(passed: bool) -> Proof {
        Proof {
            step: "panel:test".to_owned(),
            fingerprint: "abc".to_owned(),
            passed,
            finished_at_secs: now_secs(),
            took_millis: 10,
            ran_in: "work".to_owned(),
            log: Some(PathBuf::from("/logs/a.log")),
        }
    }

    #[test]
    fn the_last_result_for_the_same_files_counts() {
        let folder = tempfile::tempdir().unwrap();
        let proofs = Proofs {
            folder: folder.path().to_owned(),
        };
        assert_eq!(proofs.find("panel:test", "abc"), None);
        proofs.save(&proof(true)).unwrap();
        proofs.save(&proof(false)).unwrap();
        assert_eq!(proofs.find("panel:test", "abc"), Some(proof(false)));
        assert_eq!(proofs.find("panel:test", "other"), None);
    }

    #[test]
    fn a_result_from_another_machine_arrives_without_its_log() {
        let line = proof(true).emitted().unwrap();
        assert_eq!(
            Proof::received(&line),
            Some(Proof {
                log: None,
                ..proof(true)
            })
        );
        assert_eq!(Proof::received("panel:test ok"), None);
        let outside = Proof {
            fingerprint: "../../a".to_owned(),
            ..proof(true)
        };
        assert_eq!(Proof::received(&outside.emitted().unwrap()), None);
    }
}

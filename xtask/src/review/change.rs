//! The change under review: the working tree against a base commit, read through git. The working
//! tree, not `HEAD`, so an agent can review before committing and CI reviews its checkout.

use std::collections::{BTreeMap, HashSet};
use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::{Mutex, PoisonError};
use std::thread;

use anyhow::{Context as _, Result, anyhow, bail};
use serde::Serialize;

use crate::{CommandExt, Context};

/// The legacy reference that is read, never changed (AGENTS.md), so neither indexed nor reviewed.
const LEGACY: &str = "legacy/";

/// The branches work merges into, which CI also runs on after each push (`ci.yml`). What they
/// contain has been checked, unlike the commits a stacked branch contains.
const TRUNKS: [&str; 2] = ["origin/develop", "origin/features/v1"];

#[derive(Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Status {
    Added,
    Modified,
    Deleted,
}

pub struct FileChange {
    pub path: PathBuf,
    /// The base path of a moved file, which is compared with that path.
    pub from: Option<PathBuf>,
    pub status: Status,
    /// Working tree lines the change added or rewrote, 1 based and ascending.
    pub added: Vec<u32>,
}

pub struct Change {
    /// The full commit hash the working tree is compared with.
    pub base: String,
    pub files: Vec<FileChange>,
}

impl Change {
    /// The change from the merge base of `HEAD` and `base` (by default the base CI uses, see
    /// [`base`]) to the working tree, including untracked files that are not ignored.
    pub fn load(ctx: &Context, base: Option<&str>) -> Result<Self> {
        let base = self::base(ctx, base)?;
        let output = git(
            ctx,
            &[
                "diff",
                "--no-color",
                "--no-ext-diff",
                "--find-renames",
                "-U0",
            ],
        )
        .arg(&base)
        .output()
        .context("cannot start git diff")?;
        if !output.status.success() {
            bail!("git diff {base} failed with {}", output.status);
        }
        // Only paths and hunk headers are read; content lines may be in any encoding, and a
        // binary file is a changed file without hunks.
        let diff = String::from_utf8_lossy(&output.stdout);
        let mut files = parse_diff(&diff);
        let untracked =
            git(ctx, &["ls-files", "-z", "--others", "--exclude-standard"]).output_text()?;
        for path in untracked.split('\0').filter(|path| !path.is_empty()) {
            let lines =
                fs::read_to_string(ctx.root.join(path)).map_or(0, |text| text.lines().count());
            files.push(FileChange {
                path: PathBuf::from(path),
                from: None,
                status: Status::Added,
                added: (1..=lines as u32).collect(),
            });
        }
        // A deleted file that Git now ignores is generated output that left version control,
        // not removed code.
        let ignored = ignored(
            ctx,
            files
                .iter()
                .filter(|file| file.status == Status::Deleted)
                .map(|file| &file.path),
        )?;
        files.retain(|file| reviewed(&file.path) && !ignored.contains(&file.path));
        files.sort_by(|a, b| a.path.cmp(&b.path));
        Ok(Self { base, files })
    }

    pub fn file(&self, path: &Path) -> Option<&FileChange> {
        self.files.iter().find(|file| file.path == path)
    }

    /// Whether the change added or rewrote any working tree line of `path` in `from..=to`.
    pub fn touches_range(&self, path: &Path, from: u32, to: u32) -> bool {
        self.file(path)
            .is_some_and(|file| file.added.iter().any(|line| (from..=to).contains(line)))
    }

    /// The short form of the base commit, for output.
    pub fn short_base(&self) -> &str {
        &self.base[..self.base.len().min(9)]
    }
}

/// Whether `path` is project code rather than a legacy reference.
pub fn reviewed(path: &Path) -> bool {
    !path.starts_with(LEGACY)
}

/// Which of `paths` Git ignores.
fn ignored<'a>(
    ctx: &Context,
    paths: impl Iterator<Item = &'a PathBuf>,
) -> Result<HashSet<PathBuf>> {
    let input: String = paths.map(|path| format!("{}\0", path.display())).collect();
    if input.is_empty() {
        return Ok(HashSet::new());
    }
    let mut child = git(ctx, &["check-ignore", "--no-index", "-z", "--stdin"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .context("cannot start git check-ignore")?;
    let mut stdin = child
        .stdin
        .take()
        .ok_or_else(|| anyhow!("git check-ignore has no stdin"))?;
    let writer = thread::spawn(move || stdin.write_all(input.as_bytes()));
    let output = child.wait_with_output()?;
    writer
        .join()
        .map_err(|_| anyhow!("the git check-ignore writer panicked"))??;
    // Exit status 1 means none is ignored.
    if !matches!(output.status.code(), Some(0 | 1)) {
        bail!("git check-ignore failed with {}", output.status);
    }
    Ok(String::from_utf8_lossy(&output.stdout)
        .split('\0')
        .filter(|path| !path.is_empty())
        .map(PathBuf::from)
        .collect())
}

/// `git args` in the repository root.
pub fn git(ctx: &Context, args: &[&str]) -> Command {
    let mut command = ctx.tool(".", "git", &["-c", "core.quotePath=false"]);
    command.args(args);
    command
}

/// The commit a change is compared with: the merge base of `HEAD` and `base`; without one, of
/// `HEAD` and the one CI names ([`Context::base`]), else of `HEAD` and the base CI uses for this
/// branch.
pub fn base(ctx: &Context, base: Option<&str>) -> Result<String> {
    match base.or(ctx.base.as_deref()) {
        Some(reference) => merge_base(ctx, reference),
        None => default_base(ctx),
    }
}

/// The commit where this branch left the base of its pull request, which is what CI compares with; before a
/// pull request exists, where it left the remote branch `HEAD` grew from most recently.
fn default_base(ctx: &Context) -> Result<String> {
    let Some(base) = pull_request_base(ctx) else {
        return merge_base(ctx, &nearest_base(ctx)?);
    };
    let is_known = |name: &str| {
        git(ctx, &["cat-file", "-e", &format!("{name}^{{commit}}")])
            .stderr(Stdio::null())
            .status()
            .is_ok_and(|status| status.success())
    };
    // The local remote branch can be behind the pull request's base, and then shows
    // the base's own commits as part of this change.
    if !is_known(&base.commit) {
        git(ctx, &["fetch", "--quiet", "origin", &base.commit])
            .status()
            .context("fetching the pull request's base")?;
    }
    let branch = format!("refs/remotes/origin/{}", base.branch);
    let branch = is_known(&branch).then_some(branch);
    newest_merge_base(ctx, &base.commit, branch.as_deref())
}

/// Where `HEAD` left the base of a pull request: `recorded` is the commit GitHub knows for it, which moves
/// only with a push, and `branch` its remote branch here, which may have been merged since.
fn newest_merge_base(ctx: &Context, recorded: &str, branch: Option<&str>) -> Result<String> {
    let Some(branch) = branch else {
        return merge_base(ctx, recorded);
    };
    // With more than one, Git takes the merge of them for the other side.
    let base = git(ctx, &["merge-base", "HEAD", recorded, branch]).output_text()?;
    Ok(base.trim().to_owned())
}

/// The base of a pull request as GitHub has it.
#[derive(Clone)]
struct PullRequestBase {
    commit: String,
    branch: String,
}

/// The base of this branch's pull request, asked once per worktree and run: GitHub takes
/// seconds to answer, and one run compares everything with the same base.
fn pull_request_base(ctx: &Context) -> Option<PullRequestBase> {
    static ASKED: Mutex<BTreeMap<PathBuf, Option<PullRequestBase>>> = Mutex::new(BTreeMap::new());
    ASKED
        .lock()
        .unwrap_or_else(PoisonError::into_inner)
        .entry(ctx.root.clone())
        .or_insert_with(|| {
            let answer = ctx
                .tool(
                    ".",
                    "gh",
                    &[
                        "pr",
                        "view",
                        "--json",
                        "baseRefOid,baseRefName",
                        "--jq",
                        ".baseRefOid, .baseRefName",
                    ],
                )
                .output_text()
                .ok()?;
            let (commit, branch) = answer.trim().split_once('\n')?;
            Some(PullRequestBase {
                commit: commit.to_owned(),
                branch: branch.to_owned(),
            })
        })
        .clone()
}

/// The remote branch missing the fewest of `HEAD`'s commits. A trunk that contains `HEAD` misses
/// none, so new work compares with the commit it starts on. Any other branch that contains `HEAD`
/// is skipped, because it can be stacked on commits no trunk has yet. So is the remote copy of the
/// current branch, which lacks only the commits not pushed yet, unless it is a trunk.
/// `ahead-behind` counts both sides for every ref in one git call.
fn nearest_base(ctx: &Context) -> Result<String> {
    let branch = git(ctx, &["symbolic-ref", "--quiet", "--short", "HEAD"])
        .output_text()
        .map(|branch| branch.trim().to_owned())
        .ok();
    let refs = git(
        ctx,
        &[
            "for-each-ref",
            "--format=%(refname) %(ahead-behind:HEAD)",
            "refs/remotes/",
        ],
    )
    .output_text()?;
    refs.lines()
        .filter_map(|line| {
            let mut fields = line.split_whitespace();
            let (name, _ahead, behind) = (fields.next()?, fields.next()?, fields.next()?);
            // `behind` is how many of HEAD's commits the ref lacks; 0 means it contains HEAD.
            let behind: u32 = behind.parse().ok()?;
            // A remote's `HEAD` only repeats the branch it points at.
            let name = name.strip_prefix("refs/remotes/")?;
            let own = name
                .split_once('/')
                .is_some_and(|(_, name)| branch.as_deref() == Some(name));
            let candidate =
                TRUNKS.contains(&name) || (behind > 0 && !own && !name.ends_with("/HEAD"));
            candidate.then(|| (behind, name.to_owned()))
        })
        .min()
        .map(|(_, name)| name)
        .ok_or_else(|| anyhow!("no remote branch to compare with; pass --base"))
}

/// The full hash of the merge base of `HEAD` and `reference`.
fn merge_base(ctx: &Context, reference: &str) -> Result<String> {
    merge_base_of(ctx, "HEAD", reference)
}

/// The full hash of the merge base of `commit` and `reference`. A shallow checkout, such as CI's
/// one commit checkout, first fetches the history it needs ([`reach_merge_base`]).
pub fn merge_base_of(ctx: &Context, commit: &str, reference: &str) -> Result<String> {
    let shallow = git(ctx, &["rev-parse", "--is-shallow-repository"]).output_text()?;
    if shallow.trim() == "true" {
        reach_merge_base(ctx, commit, reference)?;
    }
    let base = git(ctx, &["merge-base", commit, reference])
        .output_text()
        .with_context(|| {
            format!("cannot find the merge base of {commit} and {reference}; pass --base")
        })?;
    Ok(base.trim().to_string())
}

/// Fetches history into a shallow checkout until it holds the merge base of `commit` and
/// `reference`: first each of them the checkout lacks, then both histories deeper, doubling the
/// depth each time, and the whole history last.
fn reach_merge_base(ctx: &Context, commit_ref: &str, reference: &str) -> Result<()> {
    let found = || {
        git(ctx, &["merge-base", commit_ref, reference])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .is_ok_and(|status| status.success())
    };
    for wanted in [commit_ref, reference] {
        let known = git(ctx, &["cat-file", "-e", &format!("{wanted}^{{commit}}")])
            .stderr(Stdio::null())
            .status()
            .is_ok_and(|status| status.success());
        if !known {
            // A checkout of one branch has no other remote branches.
            let refspec = match wanted.strip_prefix("origin/") {
                Some(branch) => format!("+refs/heads/{branch}:refs/remotes/origin/{branch}"),
                None => wanted.to_owned(),
            };
            fetch(ctx, &["--depth=1", "origin", &refspec])?;
        }
    }
    let tips = [commit(ctx, commit_ref)?, commit(ctx, reference)?];
    for depth in [32, 64, 128, 256, 512, 1024] {
        if found() {
            return Ok(());
        }
        fetch(
            ctx,
            &[&format!("--deepen={depth}"), "origin", &tips[0], &tips[1]],
        )?;
    }
    if found() {
        return Ok(());
    }
    fetch(ctx, &["--unshallow", "origin", &tips[0], &tips[1]])
}

fn fetch(ctx: &Context, args: &[&str]) -> Result<()> {
    git(ctx, &["fetch", "--quiet", "--no-tags"])
        .args(args)
        .run()
        .context("fetching the history the merge base needs")
}

/// The full hash of `reference`.
pub fn commit(ctx: &Context, reference: &str) -> Result<String> {
    let hash = git(
        ctx,
        &["rev-parse", "--verify", &format!("{reference}^{{commit}}")],
    )
    .output_text()?;
    Ok(hash.trim().to_string())
}

/// Every reviewed file at `commit` whose path passes `wanted`, with its contents.
pub fn files_at(
    ctx: &Context,
    commit: &str,
    wanted: impl Fn(&Path) -> bool,
) -> Result<BTreeMap<PathBuf, String>> {
    let listing = git(ctx, &["ls-tree", "-r", "-z", "--full-tree", commit]).output_text()?;
    let mut paths = Vec::new();
    let mut objects = String::new();
    for entry in listing.split('\0').filter(|entry| !entry.is_empty()) {
        let Some((meta, path)) = entry.split_once('\t') else {
            continue;
        };
        let mut fields = meta.split(' ');
        let (Some(_mode), Some("blob"), Some(object)) =
            (fields.next(), fields.next(), fields.next())
        else {
            continue;
        };
        let path = PathBuf::from(path);
        if reviewed(&path) && wanted(&path) {
            objects.push_str(object);
            objects.push('\n');
            paths.push(path);
        }
    }
    let blobs = cat_blobs(ctx, objects)?;
    Ok(paths
        .into_iter()
        .zip(blobs)
        .filter_map(|(path, blob)| Some((path, String::from_utf8(blob).ok()?)))
        .collect())
}

/// The path of every reviewed file at `commit`, of any type.
pub fn paths_at(ctx: &Context, commit: &str) -> Result<Vec<PathBuf>> {
    let listing = git(
        ctx,
        &["ls-tree", "-r", "-z", "--name-only", "--full-tree", commit],
    )
    .output_text()?;
    Ok(listing
        .split('\0')
        .map(PathBuf::from)
        .filter(|path| !path.as_os_str().is_empty() && reviewed(path))
        .collect())
}

/// The path of every reviewed file of the working tree, of any type: tracked or untracked, not
/// ignored, and present on disk (a deletion not yet staged is gone).
pub fn working_paths(ctx: &Context) -> Result<Vec<PathBuf>> {
    let listing = git(
        ctx,
        &[
            "ls-files",
            "-z",
            "--cached",
            "--others",
            "--exclude-standard",
        ],
    )
    .output_text()?;
    let mut paths: Vec<PathBuf> = listing
        .split('\0')
        .map(PathBuf::from)
        .filter(|path| {
            !path.as_os_str().is_empty() && reviewed(path) && ctx.root.join(path).exists()
        })
        .collect();
    paths.sort();
    paths.dedup();
    Ok(paths)
}

/// The Git pathspec that leaves the legacy reference out.
pub fn legacy_exclude() -> String {
    format!(":(exclude){LEGACY}")
}

/// Every reviewed file of the working tree (tracked or untracked, not ignored, plus the generated
/// sources `.ignore` re-includes) whose path passes `wanted`, with its contents. Generated code
/// calls handwritten code, so references from it count.
pub fn working_files(
    ctx: &Context,
    wanted: impl Fn(&Path) -> bool,
) -> Result<BTreeMap<PathBuf, String>> {
    let mut listing = git(
        ctx,
        &[
            "ls-files",
            "-z",
            "--cached",
            "--others",
            "--exclude-standard",
        ],
    )
    .output_text()?;
    let generated = generated_pathspecs(ctx)?;
    if !generated.is_empty() {
        let mut command = git(
            ctx,
            &[
                "ls-files",
                "-z",
                "--others",
                "--ignored",
                "--exclude-standard",
                "--",
            ],
        );
        listing.push_str(&command.args(&generated).output_text()?);
    }
    Ok(listing
        .split('\0')
        .map(PathBuf::from)
        .filter(|path| !path.as_os_str().is_empty() && reviewed(path) && wanted(path))
        .filter_map(|path| {
            let text = fs::read_to_string(ctx.root.join(&path)).ok()?;
            Some((path, text))
        })
        .collect())
}

/// The generated source paths `.ignore` re-includes for search (`!pattern` lines), as Git glob
/// pathspecs.
fn generated_pathspecs(ctx: &Context) -> Result<Vec<String>> {
    let path = ctx.root.join(".ignore");
    let text = match fs::read_to_string(&path) {
        Ok(text) => text,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(Vec::new()),
        Err(error) => return Err(error).with_context(|| format!("cannot read {}", path.display())),
    };
    Ok(text
        .lines()
        .filter_map(|line| line.trim().strip_prefix('!'))
        .map(|pattern| {
            let pattern = pattern.trim_start_matches('/');
            match pattern.strip_suffix('/') {
                Some(directory) => format!(":(glob){directory}/**"),
                None => format!(":(glob){pattern}"),
            }
        })
        .collect())
}

/// The contents of `path` at `commit`, or `None` when it did not exist there.
pub fn file_at(ctx: &Context, commit: &str, path: &Path) -> Result<Option<String>> {
    let output = git(ctx, &["show"])
        .arg(format!("{commit}:{}", path.display()))
        .stderr(Stdio::null())
        .output()
        .context("cannot start git")?;
    Ok(output
        .status
        .success()
        .then(|| String::from_utf8_lossy(&output.stdout).into_owned()))
}

/// Reads the blobs named one per line in `objects` through a single `git cat-file --batch`.
fn cat_blobs(ctx: &Context, objects: String) -> Result<Vec<Vec<u8>>> {
    let mut child = git(ctx, &["cat-file", "--batch"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .context("cannot start git cat-file")?;
    let mut stdin = child
        .stdin
        .take()
        .ok_or_else(|| anyhow!("git cat-file has no stdin"))?;
    let count = objects.lines().count();
    // Written from its own thread: git blocks on a full stdout while we would block on stdin.
    let writer = thread::spawn(move || stdin.write_all(objects.as_bytes()));
    let mut reader = BufReader::new(
        child
            .stdout
            .take()
            .ok_or_else(|| anyhow!("git cat-file has no stdout"))?,
    );
    let mut blobs = Vec::with_capacity(count);
    let mut header = String::new();
    for _ in 0..count {
        header.clear();
        reader.read_line(&mut header)?;
        let size = header
            .trim_end()
            .rsplit(' ')
            .next()
            .and_then(|size| size.parse::<usize>().ok())
            .ok_or_else(|| anyhow!("git cat-file printed {header:?}"))?;
        let mut blob = vec![0; size + 1];
        reader.read_exact(&mut blob)?;
        blob.pop();
        blobs.push(blob);
    }
    writer
        .join()
        .map_err(|_| anyhow!("the git cat-file writer panicked"))??;
    if !child.wait()?.success() {
        bail!("git cat-file failed");
    }
    Ok(blobs)
}

/// The files and line numbers of a `git diff -U0`.
fn parse_diff(diff: &str) -> Vec<FileChange> {
    let mut files: Vec<FileChange> = Vec::new();
    for line in diff.lines() {
        if let Some(paths) = line.strip_prefix("diff --git ") {
            // `a/<path> b/<path>` with the same path twice; a move names both paths on its
            // `rename from` and `rename to` lines instead.
            let path = paths.get(2..paths.len().div_ceil(2) - 1).unwrap_or(paths);
            files.push(FileChange {
                path: PathBuf::from(path),
                from: None,
                status: Status::Modified,
                added: Vec::new(),
            });
            continue;
        }
        let Some(file) = files.last_mut() else {
            continue;
        };
        if let Some(from) = line.strip_prefix("rename from ") {
            file.from = Some(PathBuf::from(from));
        } else if let Some(to) = line.strip_prefix("rename to ") {
            file.path = PathBuf::from(to);
        } else if line.starts_with("new file mode") {
            file.status = Status::Added;
        } else if line.starts_with("deleted file mode") {
            file.status = Status::Deleted;
        } else if let Some(hunk) = line.strip_prefix("@@ -") {
            // `@@ -<base range> +<working tree range> @@`
            let added = hunk
                .split(' ')
                .nth(1)
                .and_then(|range| range.strip_prefix('+'))
                .map(parse_range);
            if let Some((start, count)) = added {
                file.added.extend(start..start + count);
            }
        }
    }
    files
}

/// `start,count` or `start` (count 1) from a hunk header.
fn parse_range(range: &str) -> (u32, u32) {
    let (start, count) = range.split_once(',').unwrap_or((range, "1"));
    (start.parse().unwrap_or(0), count.parse().unwrap_or(0))
}

#[cfg(test)]
mod tests {
    use super::*;

    use crate::test_support::{TempRoot, refusal};

    #[test]
    fn findings_land_on_the_lines_a_hunk_added() {
        let diff = "diff --git a/src/a.rs b/src/a.rs\n\
                    @@ -1 +5,3 @@ fn a()\n\
                    @@ -20,2 +30,0 @@\n\
                    @@ -40 +41 @@\n";
        let lines: Vec<(String, Vec<u32>)> = parse_diff(diff)
            .into_iter()
            .map(|file| (file.path.display().to_string(), file.added))
            .collect();
        assert_eq!(lines, [("src/a.rs".to_owned(), vec![5, 6, 7, 41])]);
    }

    #[test]
    fn a_moved_file_keeps_its_base_path() {
        let diff = "diff --git a/old/a.rs b/new/a.rs\n\
                    similarity index 90%\n\
                    rename from old/a.rs\n\
                    rename to new/a.rs\n\
                    @@ -3 +3 @@\n\
                    diff --git a/gone.rs b/gone.rs\n\
                    deleted file mode 100644\n\
                    @@ -1,2 +0,0 @@\n";
        let files = parse_diff(diff);
        assert_eq!(files[0].path, Path::new("new/a.rs"));
        assert_eq!(files[0].from.as_deref(), Some(Path::new("old/a.rs")));
        assert_eq!(files[0].added, [3]);
        assert!(files[1].status == Status::Deleted && files[1].added.is_empty());
    }

    #[test]
    fn a_stacked_branch_compares_with_the_branch_it_grew_from() {
        // The remote has `develop` with one commit and `features/v1` one commit further; `HEAD`
        // is the branch `features/x`, two commits beyond `features/v1`.
        let root = TempRoot::new();
        root.git(&["init", "--quiet", "--initial-branch=develop"]);
        root.commit("develop");
        root.git(&["update-ref", "refs/remotes/origin/develop", "HEAD"]);
        root.git(&[
            "symbolic-ref",
            "refs/remotes/origin/HEAD",
            "refs/remotes/origin/develop",
        ]);
        root.commit("features/v1");
        root.git(&["update-ref", "refs/remotes/origin/features/v1", "HEAD"]);
        root.git(&["checkout", "--quiet", "-b", "features/x"]);
        root.commit("one");
        // Pushed after its first commit; the second is not pushed yet.
        root.git(&["update-ref", "refs/remotes/origin/features/x", "HEAD"]);
        root.commit("two");
        // A branch stacked on this one, which already contains HEAD.
        root.git(&["update-ref", "refs/remotes/origin/features/y", "HEAD"]);
        assert_eq!(nearest_base(&root.ctx).unwrap(), "origin/features/v1");
    }

    #[test]
    fn work_that_starts_on_the_trunk_compares_with_the_trunk() {
        // `other` left the trunk at its first commit. The trunk then grew to where `HEAD` starts,
        // and one commit past it.
        let root = TempRoot::new();
        root.git(&["init", "--quiet", "--initial-branch=features/v1"]);
        root.commit("first");
        root.git(&["update-ref", "refs/remotes/origin/other", "HEAD"]);
        root.commit("start");
        let start = root.git(&["rev-parse", "HEAD"]).trim().to_owned();
        let trunk = "refs/remotes/origin/features/v1";
        root.commit("past the start");
        root.git(&["update-ref", trunk, "HEAD"]);
        // On the trunk's own branch and on a new one, which a stacked branch also contains.
        root.git(&["reset", "--quiet", "--hard", &start]);
        root.git(&["update-ref", "refs/remotes/origin/stacked", &start]);
        for branch in ["features/v1", "fix/x"] {
            root.git(&["checkout", "--quiet", "-B", branch]);
            assert_eq!(nearest_base(&root.ctx).unwrap(), "origin/features/v1");
        }
        assert_eq!(merge_base(&root.ctx, "origin/features/v1").unwrap(), start);

        // The first commit of its own leaves the trunk, and is all that the change holds.
        root.commit("own work");
        assert_eq!(nearest_base(&root.ctx).unwrap(), "origin/features/v1");
        assert_eq!(merge_base(&root.ctx, "origin/features/v1").unwrap(), start);
    }

    #[test]
    fn a_base_merged_in_but_not_pushed_is_no_part_of_the_change() {
        let root = TempRoot::new();
        root.git(&["init", "--quiet", "--initial-branch=features/v1"]);
        root.commit("start");
        let recorded = root.git(&["rev-parse", "HEAD"]).trim().to_owned();
        root.commit("somebody else's");
        let newest = root.git(&["rev-parse", "HEAD"]).trim().to_owned();
        let trunk = "refs/remotes/origin/features/v1";
        root.git(&["update-ref", trunk, "HEAD"]);
        root.git(&["checkout", "--quiet", "-B", "fix/x", &recorded]);
        root.commit("own work");
        let base = |branch| newest_merge_base(&root.ctx, &recorded, branch).unwrap();
        assert_eq!(base(Some(trunk)), recorded);

        root.git(&["merge", "--quiet", "--no-edit", trunk]);
        assert_eq!(base(Some(trunk)), newest);
        // GitHub can know a newer base than this checkout.
        root.git(&["update-ref", trunk, &recorded]);
        assert_eq!(
            newest_merge_base(&root.ctx, &newest, Some(trunk)).unwrap(),
            newest
        );
        assert_eq!(base(None), recorded);
    }

    #[test]
    fn a_shallow_checkout_fetches_history_until_it_holds_the_merge_base() {
        // `develop` moved three commits past `A`, where `feature` grew forty.
        let origin = TempRoot::new();
        origin.git(&["init", "--quiet", "--initial-branch=develop"]);
        // GitHub serves any commit a branch reaches, as the checkout asks for its base by hash.
        origin.git(&["config", "uploadpack.allowReachableSHA1InWant", "true"]);
        origin.commit("before A");
        origin.commit("A");
        let a = origin.git(&["rev-parse", "HEAD"]).trim().to_owned();
        origin.git(&["checkout", "--quiet", "-b", "feature"]);
        for n in 0..40 {
            origin.commit(&format!("feature {n}"));
        }
        origin.git(&["checkout", "--quiet", "develop"]);
        for n in 0..3 {
            origin.commit(&format!("develop {n}"));
        }
        let develop = origin.git(&["rev-parse", "develop"]).trim().to_owned();

        let by_hash = origin.shallow_clone("feature");
        assert_eq!(base(&by_hash.ctx, Some(&develop)).unwrap(), a);
        // A checkout of one branch lacks the remote branch it is compared with.
        let by_branch = origin.shallow_clone("feature");
        assert_eq!(base(&by_branch.ctx, Some("origin/develop")).unwrap(), a);
    }

    #[test]
    fn without_a_remote_branch_to_compare_with_the_base_must_be_passed() {
        // The only remote branches are the checked out branch itself and one that already
        // contains `HEAD`; neither is a base.
        let root = TempRoot::new();
        root.git(&["init", "--quiet", "--initial-branch=features/x"]);
        root.commit("one");
        root.git(&["update-ref", "refs/remotes/origin/features/x", "HEAD"]);
        root.commit("two");
        root.git(&["update-ref", "refs/remotes/origin/features/y", "HEAD"]);
        let error = refusal(nearest_base(&root.ctx));
        assert_eq!(error, "no remote branch to compare with; pass --base");
    }
}

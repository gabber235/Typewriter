//! Generated sources every worktree on this machine shares: what a generator wrote for a digest of its
//! inputs, kept outside the worktrees. A worktree whose generator has the same digest copies the files
//! instead of running it, and needs no turn on the machine for that.
//!
//! Each entry is a folder named after the digest with the files at their root relative paths and a
//! manifest of their sha256 sums. It appears by a rename, so a reader never sees half of one.

use std::collections::BTreeSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::SystemTime;

use anyhow::{Context as _, Result, bail};

use crate::Context;
use crate::digest::sha256;

const MANIFEST: &str = "manifest";
/// How many digests of one generator are kept, the last used ones.
const KEPT: usize = 12;

/// The sources one generator wrote, by digest.
pub struct SharedSources {
    folder: PathBuf,
}

impl SharedSources {
    /// Those of `generator` in the machine's `shared` folder. `recipe` stands for the code that runs
    /// the generator: worktrees whose code differs can write different files for the same inputs, so
    /// they do not share.
    pub fn at(shared: &Path, generator: &str, recipe: &str) -> Self {
        Self {
            folder: shared
                .join("generated")
                .join(recipe)
                .join(generator.replace('/', "-")),
        }
    }

    /// Replaces `present`, the files the generator left in this worktree before, by those kept for
    /// `digest`. False, with the worktree unchanged, when none are kept or a kept file is damaged.
    pub fn restore(&self, ctx: &Context, digest: &str, present: &[String]) -> Result<bool> {
        let entry = self.folder.join(digest);
        let Ok(manifest) = fs::read_to_string(entry.join(MANIFEST)) else {
            return Ok(false);
        };
        let mut files = BTreeSet::new();
        for line in manifest.lines() {
            let Some((sum, file)) = line.split_once(' ') else {
                return Ok(false);
            };
            if !sha256(&entry.join("files").join(file)).is_ok_and(|it| it == sum) {
                return Ok(false);
            }
            files.insert(file);
        }
        for file in present {
            if !files.contains(file.as_str()) {
                fs::remove_file(ctx.root.join(file))
                    .with_context(|| format!("cannot remove {file}"))?;
            }
        }
        for file in &files {
            copy(&entry.join("files").join(file), &ctx.root.join(file))?;
        }
        // The last use decides which entries stay.
        fs::write(entry.join("used"), "")?;
        Ok(true)
    }

    /// Keeps `files`, which the generator wrote for `digest`, for the other worktrees.
    pub fn keep(&self, ctx: &Context, digest: &str, files: &[String]) -> Result<()> {
        let entry = self.folder.join(digest);
        if entry.join(MANIFEST).exists() {
            return Ok(());
        }
        let partial = self
            .folder
            .join(format!(".{digest}-{}", std::process::id()));
        let kept = write_entry(ctx, &partial, files).and_then(|()| {
            // What is there without a manifest is damaged. Losing a race to another worktree is
            // fine, since it kept the same files.
            let _ = fs::remove_dir_all(&entry);
            match fs::rename(&partial, &entry) {
                Err(_) if entry.join(MANIFEST).exists() => Ok(()),
                renamed => renamed.context("cannot keep the generated sources"),
            }
        });
        let _ = fs::remove_dir_all(&partial);
        kept?;
        self.forget_oldest()
    }

    fn forget_oldest(&self) -> Result<()> {
        let used = |entry: &Path| {
            [entry.join("used"), entry.join(MANIFEST)]
                .iter()
                .filter_map(|file| fs::metadata(file).ok()?.modified().ok())
                .max()
                .unwrap_or(SystemTime::UNIX_EPOCH)
        };
        let mut entries: Vec<_> = fs::read_dir(&self.folder)?
            .filter_map(|entry| Some(entry.ok()?.path()))
            .filter(|entry| entry.join(MANIFEST).exists())
            .map(|entry| (used(&entry), entry))
            .collect();
        entries.sort();
        for (_, entry) in entries.iter().rev().skip(KEPT) {
            fs::remove_dir_all(entry)
                .with_context(|| format!("cannot remove {}", entry.display()))?;
        }
        Ok(())
    }
}

fn write_entry(ctx: &Context, entry: &Path, files: &[String]) -> Result<()> {
    let mut manifest = String::new();
    for file in files {
        if file.contains('\n') {
            bail!("{file:?} has a line break in its name");
        }
        let kept = entry.join("files").join(file);
        copy(&ctx.root.join(file), &kept)?;
        manifest.push_str(&format!("{} {file}\n", sha256(&kept)?));
    }
    fs::create_dir_all(entry)?;
    fs::write(entry.join(MANIFEST), manifest)?;
    Ok(())
}

/// Copies a file, creating its folder. macOS clones it, so a copy takes no space of its own.
fn copy(from: &Path, to: &Path) -> Result<()> {
    if let Some(folder) = to.parent() {
        fs::create_dir_all(folder)
            .with_context(|| format!("cannot create {}", folder.display()))?;
    }
    fs::copy(from, to)
        .with_context(|| format!("cannot copy {} to {}", from.display(), to.display()))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_support::TempRoot;

    const A: &str = "panel/lib/a.g.dart";
    const B: &str = "panel/lib/b.g.dart";

    fn names(files: &[&str]) -> Vec<String> {
        files.iter().map(|file| (*file).to_owned()).collect()
    }

    #[test]
    fn another_worktree_gets_exactly_the_files_kept_for_its_digest() {
        let cache = tempfile::tempdir().unwrap();
        let shared = SharedSources::at(cache.path(), "panel", "recipe");
        let writer = TempRoot::new();
        writer.write(A, "new");
        shared.keep(&writer.ctx, "one", &names(&[A])).unwrap();

        let reader = TempRoot::new();
        reader.write(A, "old");
        reader.write(B, "of a source that is gone");
        let present = names(&[A, B]);
        assert!(!shared.restore(&reader.ctx, "two", &present).unwrap());
        assert!(reader.path(B).exists());
        assert!(shared.restore(&reader.ctx, "one", &present).unwrap());

        assert_eq!(fs::read_to_string(reader.path(A)).unwrap(), "new");
        assert!(!reader.path(B).exists());
    }

    #[test]
    fn a_damaged_entry_is_not_used_and_changes_nothing() {
        let cache = tempfile::tempdir().unwrap();
        let shared = SharedSources::at(cache.path(), "panel", "recipe");
        let root = TempRoot::new();
        root.write(A, "good");
        shared.keep(&root.ctx, "one", &names(&[A])).unwrap();
        fs::write(shared.folder.join("one/files").join(A), "cut o").unwrap();
        root.write(A, "mine");

        assert!(!shared.restore(&root.ctx, "one", &names(&[A])).unwrap());
        assert_eq!(fs::read_to_string(root.path(A)).unwrap(), "mine");
    }

    #[test]
    fn worktrees_that_run_a_generator_differently_do_not_share() {
        let cache = tempfile::tempdir().unwrap();
        let root = TempRoot::new();
        root.write(A, "a");
        SharedSources::at(cache.path(), "panel", "before")
            .keep(&root.ctx, "one", &names(&[A]))
            .unwrap();
        let after = SharedSources::at(cache.path(), "panel", "after");
        assert!(!after.restore(&root.ctx, "one", &[]).unwrap());
    }

    #[test]
    fn the_least_recently_used_entries_are_forgotten() {
        let cache = tempfile::tempdir().unwrap();
        let shared = SharedSources::at(cache.path(), "panel", "recipe");
        let root = TempRoot::new();
        root.write(A, "a");
        let keep = |digest: &str| {
            shared.keep(&root.ctx, digest, &names(&[A])).unwrap();
            std::thread::sleep(std::time::Duration::from_millis(5));
        };
        for entry in 0..KEPT {
            keep(&entry.to_string());
        }
        assert!(shared.restore(&root.ctx, "0", &[]).unwrap());
        std::thread::sleep(std::time::Duration::from_millis(5));
        keep("newest");

        assert!(shared.restore(&root.ctx, "0", &[]).unwrap());
        assert!(shared.restore(&root.ctx, "newest", &[]).unwrap());
        assert!(!shared.restore(&root.ctx, "1", &[]).unwrap());
    }
}

//! Generated sources every worktree on this machine shares: what a generator wrote for a digest of its
//! inputs, kept outside the worktrees. A worktree whose generator has the same digest copies the files
//! instead of running it, and needs no turn on the machine for that.
//!
//! Each entry is a folder named after the digest with the files at their root relative paths and a
//! manifest of their sha256 sums. It appears by a rename, so a reader never sees half of one.
//!
//! A generator that writes for one library at a time also names the digest of each, so another worktree
//! can take the libraries it has in common with an entry whose digest differs.

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::SystemTime;

use anyhow::{Context as _, Result, bail, ensure};

use crate::Context;
use crate::digest::sha256;

const MANIFEST: &str = "manifest";
/// The digest and the name of each library an entry was written for.
const LIBRARIES: &str = "libraries";
/// How many digests of one generator are kept, the last used ones.
const KEPT: usize = 12;

/// The sources one generator wrote, by digest.
pub struct SharedSources {
    folder: PathBuf,
}

impl SharedSources {
    /// Those of `generator` in the folder `sources`. `recipe` stands for the code that runs
    /// the generator: worktrees whose code differs can write different files for the same inputs, so
    /// they do not share.
    pub fn at(sources: &Path, generator: &str, recipe: &str) -> Self {
        Self {
            folder: sources.join(recipe).join(generator.replace('/', "-")),
        }
    }

    /// Replaces `present`, the files the generator left in this worktree before, by those kept for
    /// `digest`. False, with the worktree unchanged, when none are kept or a kept file is damaged.
    pub fn restore(&self, ctx: &Context, digest: &str, present: &[String]) -> Result<bool> {
        let entry = self.folder.join(digest);
        let Some(files) = intact(&entry, |_| true) else {
            return Ok(false);
        };
        for file in present {
            if !files.contains(file) {
                fs::remove_file(ctx.root.join(file))
                    .with_context(|| format!("cannot remove {file}"))?;
            }
        }
        take(ctx, &entry, &files)?;
        Ok(true)
    }

    /// Of `libraries`, each with its digest, those some entry was written for, with that entry's files
    /// that are `of` the library.
    pub fn find(
        &self,
        libraries: &BTreeMap<String, String>,
        of: impl Fn(&str, &str) -> bool,
    ) -> BTreeMap<String, KeptLibrary> {
        let mut found = BTreeMap::new();
        for entry in self.newest_first() {
            // Another worktree can remove an entry while it is read; then it keeps nothing.
            let Ok(written) = fs::read_to_string(entry.join(LIBRARIES)) else {
                continue;
            };
            for (digest, library) in written.lines().filter_map(|line| line.split_once(' ')) {
                if found.contains_key(library)
                    || libraries.get(library).is_none_or(|it| it != digest)
                {
                    continue;
                }
                if let Some(files) = intact(&entry, |file| of(library, file)) {
                    let entry = entry.clone();
                    found.insert(library.to_owned(), KeptLibrary { entry, files });
                }
            }
        }
        found
    }

    /// Keeps `files`, which the generator wrote for `digest`, for the other worktrees, each with the
    /// sha256 it had then; `libraries` are those it wrote them for, each with its digest. Fails, keeping
    /// nothing, when a file is no longer what was written.
    pub fn keep(
        &self,
        ctx: &Context,
        digest: &str,
        files: &BTreeMap<String, String>,
        libraries: &BTreeMap<String, String>,
    ) -> Result<()> {
        let entry = self.folder.join(digest);
        if entry.join(MANIFEST).exists() {
            return Ok(());
        }
        let partial = self
            .folder
            .join(format!(".{digest}-{}", std::process::id()));
        let kept = write_entry(ctx, &partial, files, libraries).and_then(|()| {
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
        for entry in self.newest_first().iter().skip(KEPT) {
            fs::remove_dir_all(entry)
                .with_context(|| format!("cannot remove {}", entry.display()))?;
        }
        Ok(())
    }

    /// The entries, the last used one first.
    fn newest_first(&self) -> Vec<PathBuf> {
        let used = |entry: &Path| {
            [entry.join("used"), entry.join(MANIFEST)]
                .iter()
                .filter_map(|file| fs::metadata(file).ok()?.modified().ok())
                .max()
                .unwrap_or(SystemTime::UNIX_EPOCH)
        };
        let mut entries: Vec<_> = fs::read_dir(&self.folder)
            .into_iter()
            .flatten()
            .filter_map(|entry| Some(entry.ok()?.path()))
            .filter(|entry| entry.join(MANIFEST).exists())
            .map(|entry| (used(&entry), entry))
            .collect();
        entries.sort();
        entries.into_iter().rev().map(|(_, entry)| entry).collect()
    }
}

/// What an entry holds of one library.
pub struct KeptLibrary {
    entry: PathBuf,
    files: BTreeSet<String>,
}

impl KeptLibrary {
    /// Copies its files into this worktree.
    pub fn restore(&self, ctx: &Context) -> Result<()> {
        take(ctx, &self.entry, &self.files)
    }
}

/// The files of `entry` that are `wanted`; none when one is damaged or the entry is not there.
fn intact(entry: &Path, wanted: impl Fn(&str) -> bool) -> Option<BTreeSet<String>> {
    let manifest = fs::read_to_string(entry.join(MANIFEST)).ok()?;
    let mut files = BTreeSet::new();
    for line in manifest.lines() {
        let (sum, file) = line.split_once(' ')?;
        if wanted(file) {
            if !sha256(&entry.join("files").join(file)).is_ok_and(|it| it == sum) {
                return None;
            }
            files.insert(file.to_owned());
        }
    }
    Some(files)
}

fn take(ctx: &Context, entry: &Path, files: &BTreeSet<String>) -> Result<()> {
    for file in files {
        copy(&entry.join("files").join(file), &ctx.root.join(file))?;
    }
    // The last use decides which entries stay.
    fs::write(entry.join("used"), "")?;
    Ok(())
}

fn write_entry(
    ctx: &Context,
    entry: &Path,
    files: &BTreeMap<String, String>,
    libraries: &BTreeMap<String, String>,
) -> Result<()> {
    let mut manifest = String::new();
    for (file, sum) in files {
        if file.contains('\n') {
            bail!("{file:?} has a line break in its name");
        }
        let kept = entry.join("files").join(file);
        copy(&ctx.root.join(file), &kept)?;
        ensure!(
            sha256(&kept)? == *sum,
            "{file} changed after it was generated"
        );
        manifest.push_str(&format!("{sum} {file}\n"));
    }
    let libraries: String = libraries
        .iter()
        .map(|(library, digest)| format!("{digest} {library}\n"))
        .collect();
    fs::create_dir_all(entry)?;
    fs::write(entry.join(LIBRARIES), libraries)?;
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

    /// The files of `root` as they are now, for [`SharedSources::keep`].
    fn written(root: &TempRoot, files: &[&str]) -> BTreeMap<String, String> {
        files
            .iter()
            .map(|file| ((*file).to_owned(), sha256(&root.path(file)).unwrap()))
            .collect()
    }

    #[test]
    fn another_worktree_gets_exactly_the_files_kept_for_its_digest() {
        let cache = tempfile::tempdir().unwrap();
        let shared = SharedSources::at(cache.path(), "panel", "recipe");
        let writer = TempRoot::new();
        writer.write(A, "new");
        shared
            .keep(
                &writer.ctx,
                "one",
                &written(&writer, &[A]),
                &BTreeMap::new(),
            )
            .unwrap();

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
    fn a_library_is_found_in_whichever_entry_was_written_for_its_digest() {
        let cache = tempfile::tempdir().unwrap();
        let shared = SharedSources::at(cache.path(), "panel", "recipe");
        let root = TempRoot::new();
        let digests = |a: &str, b: &str| {
            BTreeMap::from([
                ("a".to_owned(), a.to_owned()),
                ("b".to_owned(), b.to_owned()),
            ])
        };
        for (entry, a, b) in [("one", "a1", "b1"), ("two", "a2", "b2")] {
            root.write(A, a);
            root.write(B, b);
            shared
                .keep(&root.ctx, entry, &written(&root, &[A, B]), &digests(a, b))
                .unwrap();
        }
        let find = |a: &str, b: &str| {
            shared.find(&digests(a, b), |library, file| {
                file == format!("panel/lib/{library}.g.dart")
            })
        };

        let reader = TempRoot::new();
        for library in find("a1", "b2").values() {
            library.restore(&reader.ctx).unwrap();
        }
        assert_eq!(fs::read_to_string(reader.path(A)).unwrap(), "a1");
        assert_eq!(fs::read_to_string(reader.path(B)).unwrap(), "b2");
        assert_eq!(find("a3", "b1").into_keys().collect::<Vec<_>>(), ["b"]);

        fs::write(shared.folder.join("one/files").join(A), "cut o").unwrap();
        assert_eq!(find("a1", "b1").into_keys().collect::<Vec<_>>(), ["b"]);
    }

    #[test]
    fn a_damaged_entry_is_not_used_and_changes_nothing() {
        let cache = tempfile::tempdir().unwrap();
        let shared = SharedSources::at(cache.path(), "panel", "recipe");
        let root = TempRoot::new();
        root.write(A, "good");
        shared
            .keep(&root.ctx, "one", &written(&root, &[A]), &BTreeMap::new())
            .unwrap();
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
            .keep(&root.ctx, "one", &written(&root, &[A]), &BTreeMap::new())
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
            shared
                .keep(&root.ctx, digest, &written(&root, &[A]), &BTreeMap::new())
                .unwrap();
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

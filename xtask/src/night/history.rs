//! What earlier nights measured and found: the `test-history` branch, as a checkout the night writes to
//! or as the fetched branch everybody else reads.

use std::collections::BTreeMap;
use std::fs;
use std::io::{Read as _, Write as _};
use std::path::{Path, PathBuf};

use anyhow::{Context as _, Result, bail};
use jiff::civil::Date;
use ruzstd::decoding::StreamingDecoder;
use ruzstd::encoding::{CompressionLevel, compress_to_vec};
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};

use super::incident::{Incident, Section};
use crate::Context;
use crate::measured::{Broken, Ran};
use crate::review::change::git;
use crate::short_list::file::Place;
use crate::short_list::{Part, TestId};
use crate::{CommandExt as _, night::incident::Merge};

const BRANCH: &str = "origin/test-history";
const INCIDENTS: &str = "incidents.json";

/// What a section of the night writes: its [`Sections`] of one, and its [`Lines`] as text.
pub const FACTS: &str = "facts.json";
pub const LINES: &str = "lines.tsv";

/// What one runner found in one section.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Facts {
    pub commit: String,
    /// What the random searches started from.
    pub seed: Option<String>,
    /// Why the section says less than all its tests, when something besides a test failed.
    pub trouble: Option<String>,
    pub units: BTreeMap<String, UnitFacts>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct UnitFacts {
    pub tests: BTreeMap<String, TestFacts>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct TestFacts {
    /// What it takes on the short list, so in its short form.
    pub millis: u64,
    pub failure: Option<Broken>,
}

impl Facts {
    pub fn add(&mut self, ran: Ran) {
        self.units.entry(ran.test.unit).or_default().tests.insert(
            ran.test.name,
            TestFacts {
                millis: ran.millis,
                failure: ran.failure,
            },
        );
    }

    pub fn test(&self, test: &TestId) -> Option<&TestFacts> {
        self.units.get(&test.unit)?.tests.get(&test.name)
    }

    pub fn failures(&self) -> impl Iterator<Item = (TestId, &TestFacts, &Broken)> {
        self.units.iter().flat_map(|(unit, facts)| {
            facts.tests.iter().filter_map(|(name, test)| {
                let id = TestId {
                    unit: unit.clone(),
                    name: name.clone(),
                };
                Some((id, test, test.failure.as_ref()?))
            })
        })
    }
}

pub type Sections = BTreeMap<Section, Facts>;

/// The lines each unit ran, by source file.
pub type Lines = BTreeMap<String, BTreeMap<String, Vec<u32>>>;

/// What the night did to the short list, for its message.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ListChange {
    pub joined: BTreeMap<Part, Vec<Place>>,
    pub left: BTreeMap<Part, Vec<Place>>,
    /// What the rules cannot settle and a person has to.
    pub complaints: Vec<String>,
}

pub enum History<'a> {
    Checkout(&'a Path),
    Branch(&'a Context),
    /// The branch as it was at a commit.
    Commit(&'a Context, &'a str),
}

impl<'a> History<'a> {
    /// The branch as it is on GitHub now, or as it was last fetched.
    pub fn fetched(ctx: &'a Context) -> Self {
        // Without a connection what is here still says something.
        let _ = git(
            ctx,
            &[
                "fetch",
                "--quiet",
                "origin",
                "+refs/heads/test-history:refs/remotes/origin/test-history",
            ],
        )
        .output();
        Self::Branch(ctx)
    }

    /// The commit the fetched branch is at, or none when this machine never fetched it.
    pub fn tip(ctx: &Context) -> Result<Option<String>> {
        if !exists(ctx, BRANCH)? {
            return Ok(None);
        }
        let commit = git(ctx, &["rev-parse", BRANCH]).output_text()?;
        Ok(Some(commit.trim().to_owned()))
    }

    /// Every night, oldest first.
    pub fn nights(&self) -> Result<Vec<Date>> {
        let names: Vec<String> = match self {
            Self::Checkout(folder) => match fs::read_dir(folder.join("nights")) {
                Ok(entries) => entries
                    .filter_map(|entry| entry.ok()?.file_name().into_string().ok())
                    .collect(),
                Err(error) if error.kind() == std::io::ErrorKind::NotFound => Vec::new(),
                Err(error) => return Err(error).context("cannot list the nights"),
            },
            // No night has run yet.
            Self::Branch(ctx) if !exists(ctx, BRANCH)? => Vec::new(),
            Self::Branch(ctx) => nights_at(ctx, BRANCH)?,
            Self::Commit(ctx, commit) => nights_at(ctx, commit)?,
        };
        let mut nights: Vec<Date> = names.iter().filter_map(|name| name.parse().ok()).collect();
        nights.sort();
        Ok(nights)
    }

    pub fn facts(&self, night: Date) -> Result<Sections> {
        self.json(&format!("nights/{night}/facts.json"))
            .map(Option::unwrap_or_default)
    }

    pub fn list_change(&self, night: Date) -> Result<ListChange> {
        self.json(&format!("nights/{night}/list.json"))
            .map(Option::unwrap_or_default)
    }

    pub fn incidents(&self) -> Result<Vec<Incident>> {
        self.json(INCIDENTS).map(Option::unwrap_or_default)
    }

    pub fn lines(&self, night: Date) -> Result<Lines> {
        let Some(bytes) = self.read(&format!("nights/{night}/lines.tsv.zst"))? else {
            return Ok(Lines::new());
        };
        let mut text = String::new();
        StreamingDecoder::new(bytes.as_slice())
            .map_err(anyhow::Error::from)
            .and_then(|mut decoder| Ok(decoder.read_to_string(&mut text)?))
            .with_context(|| format!("the lines of {night} are damaged"))?;
        parse_lines(&text)
    }

    pub fn save_facts(&self, night: Date, facts: &Sections) -> Result<()> {
        self.write_json(&format!("nights/{night}/facts.json"), facts)
    }

    pub fn save_list_change(&self, night: Date, change: &ListChange) -> Result<()> {
        self.write_json(&format!("nights/{night}/list.json"), change)
    }

    pub fn save_incidents(&self, incidents: &[Incident]) -> Result<()> {
        self.write_json(INCIDENTS, incidents)
    }

    pub fn save_lines(&self, night: Date, lines: &Lines) -> Result<()> {
        let packed = compress_to_vec(render_lines(lines).as_bytes(), CompressionLevel::Fastest);
        self.write(&format!("nights/{night}/lines.tsv.zst"), &packed)
    }

    fn json<T: DeserializeOwned>(&self, path: &str) -> Result<Option<T>> {
        self.read(path)?
            .map(|bytes| serde_json::from_slice(&bytes))
            .transpose()
            .with_context(|| format!("{path} of the test history is damaged"))
    }

    fn read(&self, path: &str) -> Result<Option<Vec<u8>>> {
        match self {
            Self::Checkout(folder) => match fs::read(folder.join(path)) {
                Ok(bytes) => Ok(Some(bytes)),
                Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(None),
                Err(error) => Err(error).with_context(|| format!("cannot read {path}")),
            },
            Self::Branch(ctx) => read_at(ctx, BRANCH, path),
            Self::Commit(ctx, commit) => read_at(ctx, commit, path),
        }
    }

    fn write_json<T: Serialize + ?Sized>(&self, path: &str, value: &T) -> Result<()> {
        self.write(path, &json_bytes(value)?)
    }

    fn write(&self, path: &str, bytes: &[u8]) -> Result<()> {
        let Self::Checkout(folder) = self else {
            bail!("only the night writes the test history");
        };
        let path = folder.join(path);
        fs::create_dir_all(path.parent().unwrap_or(folder))?;
        fs::File::create(&path)
            .and_then(|mut file| file.write_all(bytes))
            .with_context(|| format!("cannot write {}", path.display()))
    }
}

fn nights_at(ctx: &Context, reference: &str) -> Result<Vec<String>> {
    Ok(git(ctx, &["ls-tree", "--name-only", reference, "nights/"])
        .output_text()?
        .lines()
        .filter_map(|path| path.strip_prefix("nights/"))
        .map(str::to_owned)
        .collect())
}

fn read_at(ctx: &Context, reference: &str, path: &str) -> Result<Option<Vec<u8>>> {
    let output = git(ctx, &["cat-file", "blob", &format!("{reference}:{path}")])
        .output()
        .context("cannot start git")?;
    Ok(output.status.success().then_some(output.stdout))
}

/// Whether `reference` is a commit here.
fn exists(ctx: &Context, reference: &str) -> Result<bool> {
    Ok(git(ctx, &["rev-parse", "--verify", "--quiet", reference])
        .output()
        .context("cannot start git")?
        .status
        .success())
}

fn json_bytes<T: Serialize + ?Sized>(value: &T) -> Result<Vec<u8>> {
    let mut bytes = serde_json::to_vec_pretty(value)?;
    bytes.push(b'\n');
    Ok(bytes)
}

pub fn write_json<T: Serialize + ?Sized>(path: &Path, value: &T) -> Result<()> {
    fs::write(path, json_bytes(value)?).with_context(|| format!("cannot write {}", path.display()))
}

/// Every section and all lines below `folder`, where each runner left its own.
pub fn collected(folder: &Path) -> Result<(Sections, Lines)> {
    let (mut sections, mut lines) = (Sections::new(), Lines::new());
    for path in files_below(folder)? {
        let read =
            || fs::read_to_string(&path).with_context(|| format!("cannot read {}", path.display()));
        if path.ends_with(FACTS) {
            let found: Sections = serde_json::from_str(&read()?)
                .with_context(|| format!("{} is damaged", path.display()))?;
            sections.extend(found);
        } else if path.ends_with(LINES) {
            lines.extend(parse_lines(&read()?)?);
        }
    }
    Ok((sections, lines))
}

/// `<unit>\t<source>\t<n,n,n>` per unit and source.
pub fn render_lines(lines: &Lines) -> String {
    let mut text = String::new();
    for (unit, sources) in lines {
        for (source, numbers) in sources {
            let numbers: Vec<String> = numbers.iter().map(u32::to_string).collect();
            text.push_str(&format!("{unit}\t{source}\t{}\n", numbers.join(",")));
        }
    }
    text
}

pub fn parse_lines(text: &str) -> Result<Lines> {
    let mut lines = Lines::new();
    for row in text.lines() {
        let mut fields = row.splitn(3, '\t');
        let (Some(unit), Some(source), Some(numbers)) =
            (fields.next(), fields.next(), fields.next())
        else {
            bail!("{row:?} is no row of recorded lines");
        };
        lines
            .entry(unit.to_owned())
            .or_default()
            .insert(source.to_owned(), parse_numbers(numbers)?);
    }
    Ok(lines)
}

fn parse_numbers(numbers: &str) -> Result<Vec<u32>> {
    numbers
        .split(',')
        .filter(|number| !number.is_empty())
        .map(|number| {
            number
                .parse()
                .with_context(|| format!("{number:?} is no line number"))
        })
        .collect()
}

/// What a recorder left in `folder`: `<owner>/<class>.lines` for Kotlin, where `+` stands for the `:` of
/// a project's path, and `<file>.lines` for the panel, where it stands for `/`.
pub fn recorded(folder: &Path, part: Part) -> Result<Lines> {
    let mut lines = Lines::new();
    if !folder.exists() {
        return Ok(lines);
    }
    for path in files_below(folder)? {
        let Some(name) = path
            .file_name()
            .and_then(|name| name.to_str()?.strip_suffix(".lines"))
        else {
            continue;
        };
        let unit = match part {
            Part::Kotlin => {
                let project = path
                    .parent()
                    .and_then(Path::file_name)
                    .with_context(|| format!("{} is below no project", path.display()))?;
                format!("{} {name}", project.to_string_lossy().replace('+', ":"))
            }
            Part::Panel => name.replace('+', "/"),
        };
        let text = fs::read_to_string(&path)?;
        let sources = lines.entry(unit).or_default();
        for row in text.lines() {
            let (source, numbers) = row
                .split_once('\t')
                .with_context(|| format!("{} has a row without a tab", path.display()))?;
            sources.insert(source.to_owned(), parse_numbers(numbers)?);
        }
    }
    Ok(lines)
}

fn files_below(folder: &Path) -> Result<Vec<PathBuf>> {
    let mut found = Vec::new();
    let mut pending = vec![folder.to_owned()];
    while let Some(folder) = pending.pop() {
        for entry in
            fs::read_dir(&folder).with_context(|| format!("cannot read {}", folder.display()))?
        {
            let path = entry?.path();
            if path.is_dir() {
                pending.push(path);
            } else {
                found.push(path);
            }
        }
    }
    found.sort();
    Ok(found)
}

/// The merge `commit` is, by its subject: a squashed `feat: it (#12)` or `Merge pull request #12 from`.
pub fn merge(ctx: &Context, commit: &str) -> Result<Merge> {
    let subject = git(ctx, &["show", "--no-patch", "--format=%s%n%b", commit]).output_text()?;
    Ok(named_merge(commit, &subject))
}

fn named_merge(commit: &str, message: &str) -> Merge {
    let mut lines = message.lines().filter(|line| !line.trim().is_empty());
    let subject = lines.next().unwrap_or(commit);
    let digits = |text: &str| -> Option<u32> {
        let end = text
            .find(|it: char| !it.is_ascii_digit())
            .unwrap_or(text.len());
        text[..end].parse().ok()
    };
    if let Some(rest) = subject.strip_prefix("Merge pull request #") {
        // The title is the first line of the body.
        return Merge {
            commit: commit.to_owned(),
            number: digits(rest),
            title: lines.next().unwrap_or(subject).to_owned(),
        };
    }
    let number = subject.rsplit_once(" (#").and_then(|(_, it)| digits(it));
    let title = match (number, subject.rsplit_once(" (#")) {
        (Some(_), Some((title, _))) => title,
        _ => subject,
    };
    Merge {
        commit: commit.to_owned(),
        number,
        title: title.to_owned(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_support::TempRoot;

    #[test]
    fn lines_survive_packing_and_are_read_from_what_either_recorder_left() {
        let root = TempRoot::new();
        root.write(
            "out/+realm/a.OwnersTest.lines",
            "a/B.kt\t1,2,9\na/C.kt\t4\n",
        );
        root.write(
            "panel/panel+test+a_test.dart.lines",
            "panel/lib/a.dart\t7\n",
        );
        let kotlin = recorded(&root.path("out"), Part::Kotlin).unwrap();
        assert_eq!(kotlin[":realm a.OwnersTest"]["a/B.kt"], [1, 2, 9]);
        let panel = recorded(&root.path("panel"), Part::Panel).unwrap();
        assert_eq!(panel["panel/test/a_test.dart"]["panel/lib/a.dart"], [7]);

        let folder = root.dir("history");
        let history = History::Checkout(&folder);
        let night = "2026-12-30".parse().unwrap();
        history.save_lines(night, &kotlin).unwrap();
        assert_eq!(history.lines(night).unwrap(), kotlin);
        assert_eq!(history.nights().unwrap(), [night]);
    }

    #[test]
    fn a_branch_nobody_wrote_yet_is_an_empty_history() {
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        let history = History::Branch(&root.ctx);
        assert!(history.nights().unwrap().is_empty());
        assert!(history.incidents().unwrap().is_empty());
    }

    #[test]
    fn a_merge_is_named_by_its_pull_request() {
        let named = |message: &str| {
            let merge = named_merge("abc", message);
            (merge.number, merge.title)
        };
        assert_eq!(
            named("feat(realm): keep it (#12)\n"),
            (Some(12), "feat(realm): keep it".to_owned())
        );
        assert_eq!(
            named("Merge pull request #723 from a/b\n\nrefactor(panel): polish\n"),
            (Some(723), "refactor(panel): polish".to_owned())
        );
        assert_eq!(named("chore: it\n"), (None, "chore: it".to_owned()));
    }
}

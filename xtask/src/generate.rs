//! Generated sources are build output: Git ignores them and this module writes them. Each
//! generator declares its inputs and where its output lands; it runs only when the digest of its
//! inputs changed or one of its recorded outputs is missing, so a second run is a fast no op.
//!
//! Each generator names the generators whose output it builds on: the panel compiles against the
//! Skir output, and the testkit and the widgetbook build on the panel. Its digest includes the
//! generated files among its inputs, not what they were generated from, so a generator that runs
//! again and writes what it wrote before makes no other one run. Everything that shapes a
//! generator's output is therefore one of its own inputs, also when a generator it needs reads it
//! too.
//!
//! build_runner writes for one library at a time, and each has a digest of its own
//! ([`crate::dart_inputs`]). An edit inside a widget changes none, so nothing runs. When some changed, the
//! others are taken from what a worktree kept, and build_runner writes only what nobody has.
//!
//! A check names only the generators whose output it reads, so a backend check never waits for
//! Flutter.

use std::collections::{BTreeMap, BTreeSet};
use std::fs::File;
use std::sync::{Mutex, MutexGuard, PoisonError};
use std::time::Instant;

use anyhow::{Context as _, Result, bail};

use crate::dart_inputs::{self, Library, Texts};
use crate::digest::{Digest, Entry, Environment, Listing, Stamp, Sum, listed};
use crate::lock::{self, HeavyTurn};
use crate::shared_sources::{KeptLibrary, SharedSources};
use crate::{CommandExt, Context};

/// One program that writes generated sources.
struct Generator {
    name: &'static str,
    /// The generators whose output this one reads, each listed before it in [`GENERATORS`].
    needs: &'static [&'static str],
    /// The files and directories that shape its output, relative to the repository root; a `*`
    /// component matches any one. Their files are those Git lists and does not ignore, as for a
    /// Cargo build, and those the generators it builds on write there.
    inputs: &'static [&'static str],
    /// Directories the generated files land in. The generated files Git ignores there after a run
    /// are recorded, so deleting any of them reruns the generator.
    outputs: &'static [&'static str],
    /// Files written outside the generated source convention (build output, committed fixtures),
    /// recorded like generated files.
    files: &'static [&'static str],
    tool: Tool,
}

enum Tool {
    /// Skir generation, its transport and operation generators and the subscription ConfigMaps.
    Protocol,
    /// `build_runner` in the Dart package at this path.
    BuildRunner(&'static str),
    /// The fixtures other hosts read from the Kotlin SDK: the canonical read schema, the compiled
    /// control fixtures the panel embeds, and the expression differential corpus.
    SdkFixtures,
    /// The example realm the testkit embeds: the catalog, content and starting values a Realm on the
    /// real extensions sends the panel.
    ExampleRealm,
    /// The panel's creation edit and the catalog and seed it applies to, which the Realm commits
    /// in `PanelCreationCommitTest`; written by a testkit tool that needs the Flutter engine.
    CreationFixtures,
    /// The frame vectors every transport's assembler reads, planned by the backend framer.
    FrameVectors,
}

impl Tool {
    /// The command printing the exact version of the toolchain that generates the output.
    fn version(&self) -> (&'static str, &'static [&'static str]) {
        match self {
            Tool::Protocol => ("bun", &["--revision"]),
            Tool::BuildRunner(_) => ("dart", &["--version"]),
            Tool::SdkFixtures | Tool::ExampleRealm => ("java", &["-version"]),
            Tool::CreationFixtures => ("dart", &["--version"]),
            Tool::FrameVectors => ("rustc", &["--version"]),
        }
    }

    /// Whether it runs Gradle in `services`, which takes turns with a stack's Gradle build
    /// ([`lock::services_gradle_turn`]).
    fn runs_gradle(&self) -> bool {
        matches!(self, Tool::SdkFixtures | Tool::ExampleRealm)
    }
}

/// The generated expressions and the results Kotlin computed, which the panel evaluates too.
/// Where the creation fixtures land, as resources of the Realm's tests.
const CREATION_FIXTURES: &str = "services/runtime/realm/src/test/resources/creation";

/// Where the frame vectors land, beside the transport contracts every host implements.
const FRAME_VECTORS: &str = "skir-src/transport/v1/fixtures/frames.json";

/// The frame vector writer's own Cargo target. The backend's shared target grows to tens of GB,
/// while this one holds only the writer's dependencies, built without debug info: under a GB.
const FRAME_VECTORS_TARGET: &str = ".xtask/frame-vectors-target";

pub const SDK_EXPRESSION_CORPUS: &str =
    "services/sdk/typewriter-api/build/fixtures/expression_corpus.json";

const GENERATORS: &[Generator] = &[
    Generator {
        name: "protocol",
        needs: &[],
        inputs: &[
            "skir-src",
            "skir.yml",
            "package.json",
            "bun.lock",
            "services/protocol/generate.ts",
            "services/protocol/transport-routes.yaml",
            "services/protocol/unicode",
            "services/protocol/skir-gen",
            // Each component's deployment names its subscription ConfigMap and must load it.
            "backend/*/*/deploy/base",
        ],
        outputs: &[
            "backend/wasmcloud-utils/src/skirout",
            "backend/wasmcloud-utils/src/transport_routes/skirout",
            "panel/lib/infrastructure/protocols/skir/skirout",
            "panel/lib/infrastructure/messaging/generated/skirout",
            "panel/lib/infrastructure/protocols/operations/skirout",
            "services/protocol/src/main/kotlin/skirout",
            "services/protocol/transport-adapters/kotlin/skirout",
            "services/sdk/typewriter-api/src/main/skirout",
        ],
        files: &[],
        tool: Tool::Protocol,
    },
    // Before the SDK fixtures, which it does not build on: while a stack's Gradle build holds the
    // Gradle turn the SDK fixtures wait for, the panel generates.
    build_runner(
        "panel",
        &["protocol"],
        &[
            "panel/lib",
            "panel/build.yaml",
            "panel/pubspec.yaml",
            "panel/pubspec.lock",
        ],
        &["panel/lib"],
    ),
    Generator {
        name: "sdk-fixtures",
        // The SDK compiles against the Skir types.
        needs: &["protocol"],
        // Every module on the writer's classpath, the processor that generates part of it, and the
        // build that compiles them.
        inputs: &[
            "services/sdk/typewriter-api/build.gradle.kts",
            "services/sdk/typewriter-api/src/main",
            "services/sdk/typewriter-api/src/testFixtures",
            "services/sdk/typewriter-contracts/build.gradle.kts",
            "services/sdk/typewriter-contracts/src/main",
            "services/sdk/typewriter-codegen/build.gradle.kts",
            "services/sdk/typewriter-codegen/src/main",
            "services/testing/typewriter-test-kit/build.gradle.kts",
            "services/testing/typewriter-test-kit/src/main",
            "services/platform/failures/build.gradle.kts",
            "services/platform/failures/src/main",
            "services/protocol/build.gradle.kts",
            "services/protocol/src/main",
            "services/imprint/build.gradle.kts",
            "services/imprint/settings.gradle.kts",
            "services/imprint/model/build.gradle.kts",
            "services/imprint/model/src/main",
            "services/build-logic",
            "services/build.gradle.kts",
            "services/settings.gradle.kts",
            "services/gradle.properties",
            "services/gradle",
            "services/gradlew",
            "services/libs.versions.toml",
            "panel/testkit/tool/update_compiled_sdk_control_fixture.py",
        ],
        outputs: &[],
        files: &[
            SDK_EXPRESSION_CORPUS,
            "skir-src/editor/v1/fixtures/canonical_read_models.json",
            "panel/testkit/lib/src/shared/editors/presentation/compiled_sdk_control_fixture.dart",
        ],
        tool: Tool::SdkFixtures,
    },
    Generator {
        name: "example-realm",
        // Every module compiles against the Skir types.
        needs: &["protocol"],
        // The writer and every module of the artifacts it loads, with the build that packs them.
        inputs: &[
            "services/testing/example-realm/build.gradle.kts",
            "services/testing/example-realm/src/main",
            "services/testing/typewriter-test-kit/build.gradle.kts",
            "services/testing/typewriter-test-kit/src/main",
            "services/testing/realm-route-fixtures/build.gradle.kts",
            "services/testing/realm-route-fixtures/src/common",
            "services/extensions/basic/build.gradle.kts",
            "services/extensions/basic/src/common",
            "services/extensions/basic/src/capabilityMinecraft",
            "services/extensions/basic/src/enginePaper",
            "services/extensions/conformance/build.gradle.kts",
            "services/extensions/conformance/src/common",
            "services/extensions/conformance/src/capabilityMinecraft",
            "services/runtime/*/build.gradle.kts",
            "services/runtime/*/src/main",
            "services/runtime/*/src/testFixtures",
            "services/runtime/*/*/build.gradle.kts",
            "services/runtime/*/*/src/main",
            "services/runtime/*/*/src/testFixtures",
            "services/runtime/*/*/*/build.gradle.kts",
            "services/runtime/*/*/*/src/main",
            "services/platform",
            "services/sdk/*/build.gradle.kts",
            "services/sdk/*/src/main",
            "services/sdk/*/src/testFixtures",
            "services/protocol/build.gradle.kts",
            "services/protocol/src/main",
            "services/protocol/transport-adapters/kotlin",
            "services/imprint",
            "services/build-logic",
            "services/build.gradle.kts",
            "services/settings.gradle.kts",
            "services/gradle.properties",
            "services/gradle",
            "services/gradlew",
            "services/libs.versions.toml",
            "panel/testkit/tool/embed_example_realm.py",
        ],
        outputs: &[],
        files: &["panel/testkit/lib/src/authoring/example_realm_data.dart"],
        tool: Tool::ExampleRealm,
    },
    // The testkit embeds the compiled SDK control fixture and the example realm.
    build_runner(
        "panel/testkit",
        &["panel", "sdk-fixtures", "example-realm"],
        // Its generators resolve the panel's types from the panel's sources.
        &[
            "panel/lib",
            "panel/pubspec.yaml",
            "panel/testkit/lib",
            "panel/testkit/build.yaml",
            "panel/testkit/pubspec.yaml",
            "panel/testkit/pubspec.lock",
        ],
        &["panel/testkit/lib"],
    ),
    Generator {
        name: "creation-fixtures",
        needs: &["panel/testkit"],
        inputs: &[
            "panel/lib",
            "panel/pubspec.yaml",
            "panel/pubspec.lock",
            "panel/testkit/lib",
            "panel/testkit/tool/write_creation_fixtures.dart",
            "panel/testkit/pubspec.yaml",
            "panel/testkit/pubspec.lock",
        ],
        outputs: &[],
        files: &[
            "services/runtime/realm/src/test/resources/creation/catalog.skir",
            "services/runtime/realm/src/test/resources/creation/seed.skir",
            "services/runtime/realm/src/test/resources/creation/edit.skir",
        ],
        tool: Tool::CreationFixtures,
    },
    build_runner(
        "panel/widgetbook",
        &["panel/testkit"],
        // Its stories show the panel's and the testkit's types, which its generator resolves from
        // their sources.
        &[
            "panel/lib",
            "panel/pubspec.yaml",
            "panel/testkit/lib",
            "panel/testkit/pubspec.yaml",
            "panel/widgetbook/lib",
            "panel/widgetbook/build.yaml",
            "panel/widgetbook/pubspec.yaml",
            "panel/widgetbook/pubspec.lock",
        ],
        &["panel/widgetbook/lib"],
    ),
    Generator {
        name: "frame-vectors",
        // The writer compiles against the backend's Skir types.
        needs: &["protocol"],
        inputs: &[
            "backend/Cargo.toml",
            "backend/Cargo.lock",
            "backend/wasmcloud-utils/Cargo.toml",
            "backend/wasmcloud-utils/src/transport",
            "backend/wasmcloud-utils/src/transport_routes",
            "backend/wasmcloud-utils/examples/write_frame_vectors.rs",
        ],
        outputs: &[],
        files: &[FRAME_VECTORS],
        tool: Tool::FrameVectors,
    },
];

const fn build_runner(
    package: &'static str,
    needs: &'static [&'static str],
    inputs: &'static [&'static str],
    outputs: &'static [&'static str],
) -> Generator {
    Generator {
        name: package,
        needs,
        inputs,
        outputs,
        files: &[],
        tool: Tool::BuildRunner(package),
    }
}

/// Every generator's name, for a caller that needs all of their output.
pub const ALL: [&str; 8] = [
    "protocol",
    "panel",
    "sdk-fixtures",
    "example-realm",
    "panel/testkit",
    "creation-fixtures",
    "panel/widgetbook",
    "frame-vectors",
];

/// Brings the named generators and their dependencies up to date, printing to the terminal.
/// Takes a heavy turn for each generator that has to run, so a run with nothing stale never queues
/// behind another build.
pub fn generate(ctx: &Context, names: &[&str]) -> Result<()> {
    bring_up_to_date(ctx, None, &selection(names)?, Lock::ForEachRun)
}

/// What the panel app and its end to end drives compile against: the Skir and build_runner
/// sources of the panel and of the testkit the drives import, and what they build on. The
/// creation fixtures, the widgetbook and the frame vectors feed other suites only.
pub const PANEL_APP: [&str; 1] = ["panel/testkit"];

/// Brings only the protocol's generated sources up to date: the Skir types the services and the
/// backend compile against, all the game suite needs. Takes the heavy turn as [`generate`] does.
pub fn protocol(ctx: &Context) -> Result<()> {
    generate(ctx, &["protocol"])
}

/// The protocol's generated sources, root relative, which the backend's Cargo builds compile
/// against although Git ignores them.
pub fn protocol_files(ctx: &Context) -> Result<Vec<String>> {
    named("protocol")?.output_files(ctx)
}

/// The generators `names` and those they build on, with output in `log`, or on the terminal, for
/// a caller that already holds the heavy turn: the graph's heavy step, a Cargo build, a stack's
/// builds.
pub fn step(ctx: &Context, log: Option<&File>, names: &[&str]) -> Result<()> {
    bring_up_to_date(ctx, log, &selection(names)?, Lock::Held)
}

/// Whether the generators `names` and those they build on are current, after taking what other
/// worktrees generated from the same inputs, so [`step`] would run nothing.
pub fn is_up_to_date(ctx: &Context, names: &[&str]) -> Result<bool> {
    is_up_to_date_over(ctx, &selection(names)?)
}

/// The files the generators `names` and those they build on wrote, root relative.
pub fn outputs(ctx: &Context, names: &[&str]) -> Result<Vec<String>> {
    let mut files = Vec::new();
    for generator in selection(names)? {
        files.extend(generator.output_files(ctx)?);
    }
    files.sort();
    files.dedup();
    Ok(files)
}

fn named(name: &str) -> Result<&'static Generator> {
    match GENERATORS.iter().find(|it| it.name == name) {
        Some(generator) => Ok(generator),
        None => bail!("no generator is named {name}"),
    }
}

/// The generators `names` and every generator they build on, in [`GENERATORS`] order, which runs
/// each after those it builds on.
fn selection(names: &[&str]) -> Result<Vec<&'static Generator>> {
    let mut wanted = names
        .iter()
        .map(|name| named(name).map(|it| it.name))
        .collect::<Result<Vec<_>>>()?;
    for generator in GENERATORS.iter().rev() {
        if wanted.contains(&generator.name) {
            wanted.extend(generator.needs);
        }
    }
    Ok(GENERATORS
        .iter()
        .filter(|generator| wanted.contains(&generator.name))
        .collect())
}

/// Who holds the heavy turn while generators run.
enum Lock {
    /// The caller does: the graph's heavy step.
    Held,
    /// Taken for each generator that has to run, since one takes hundreds of times what another does.
    ForEachRun,
}

/// How often a generator runs for one request while its inputs keep changing under it.
const MAX_RUNS: usize = 3;

/// A generator found or brought up to date, for the ones that build on it.
struct Current<'a> {
    generator: &'a Generator,
    /// The files its stamp vouches for, root relative.
    outputs: Vec<String>,
}

fn bring_up_to_date(
    ctx: &Context,
    log: Option<&File>,
    generators: &[&Generator],
    lock: Lock,
) -> Result<()> {
    let mut current = Vec::new();
    for generator in generators {
        // Held until the generator is stamped, so a thread that finds it stale meanwhile waits
        // and then finds it current.
        let _turn = turn(generator);
        if let Some(outputs) = existing(ctx, log, generator, &current)? {
            current.push(Current { generator, outputs });
            continue;
        }
        let mut held = None;
        if matches!(lock, Lock::ForEachRun) {
            let own = held.insert(HeavyTurn::acquire(&format!("generate {}", generator.name))?);
            // Until it is done, so a run that stops early counts as failed.
            own.record_outcome(false);
            // Another worktree may have generated the same while this one waited.
            if let Some(outputs) = existing(ctx, log, generator, &current)? {
                current.push(Current { generator, outputs });
                continue;
            }
        }
        // Its Gradle run takes turns with a stack's Gradle build beside it; the turn is taken
        // before the clock starts, so the time is the generator's own.
        let gradle = generator
            .tool
            .runs_gradle()
            .then(lock::services_gradle_turn)
            .transpose()?;
        say(log, &format!("generate {}", generator.name))?;
        let started = Instant::now();
        let inputs = run_on_settled_inputs(ctx, log, generator, &current)
            .with_context(|| format!("cannot generate {}", generator.name))?;
        drop(gradle);
        say(
            log,
            &format!(
                "generated {} in {:.1} s",
                generator.name,
                started.elapsed().as_secs_f32()
            ),
        )?;
        let outputs = record(ctx, generator, &inputs.digest)?;
        if let Some(turn) = &mut held {
            turn.record_outcome(true);
        }
        // A machine without room for the copy still has its own sources.
        if let Err(error) = keep(ctx, generator, &inputs, &outputs) {
            say(
                log,
                &format!("other worktrees cannot reuse {}: {error:#}", generator.name),
            )?;
        }
        current.push(Current {
            generator,
            outputs: files(&outputs),
        });
    }
    Ok(())
}

/// Keeps `outputs`, as they were recorded, for the other worktrees under the `inputs` they were written
/// for. It reads no input again: an edit since then would file this output under the edited text.
fn keep(ctx: &Context, generator: &Generator, inputs: &Inputs, outputs: &[Sum]) -> Result<()> {
    let Some(shared) = generator.shared(ctx) else {
        return Ok(());
    };
    let outputs = outputs
        .iter()
        .filter_map(Sum::file)
        .map(|(file, sum)| (file.to_owned(), sum.to_owned()))
        .collect();
    shared.keep(
        ctx,
        &inputs.digest.hex(),
        &outputs,
        &digests(&inputs.libraries),
    )
}

fn files(sums: &[Sum]) -> Vec<String> {
    sums.iter()
        .filter_map(Sum::file)
        .map(|(file, _)| file.to_owned())
        .collect()
}

/// The output of `generator` for its inputs as they are now, when this worktree has it or can take
/// it from another one.
fn existing(
    ctx: &Context,
    log: Option<&File>,
    generator: &Generator,
    current: &[Current],
) -> Result<Option<Vec<String>>> {
    let inputs = generator.inputs(ctx, current)?;
    if let Some(outputs) = recorded(ctx, generator, &inputs.digest) {
        return Ok(Some(outputs));
    }
    if !restored(ctx, generator, &inputs)? {
        return Ok(None);
    }
    say(log, &format!("restored {}", generator.name))?;
    let outputs = record(ctx, generator, &inputs.digest)?;
    Ok(Some(files(&outputs)))
}

/// Replaces the output of `generator` by what a worktree with the same inputs generated, or what
/// several did for each of its libraries, when all of it is there.
fn restored(ctx: &Context, generator: &Generator, inputs: &Inputs) -> Result<bool> {
    let Some(shared) = generator.shared(ctx) else {
        return Ok(false);
    };
    if shared.restore(ctx, &inputs.digest.hex(), &generator.output_files(ctx)?)? {
        return Ok(true);
    }
    let libraries = &inputs.libraries;
    let kept = shared.find(&digests(libraries), wrote);
    if libraries.is_empty() || kept.len() < libraries.len() {
        return Ok(false);
    }
    generator.take(ctx, &kept)?;
    Ok(true)
}

fn digests(libraries: &[Library]) -> BTreeMap<String, String> {
    libraries
        .iter()
        .map(|it| (it.file.clone(), it.digest.clone()))
        .collect()
}

/// Whether build_runner writes `file` for the library whose main file is `library`.
fn wrote(library: &str, file: &str) -> bool {
    file.strip_prefix(library.trim_end_matches(".dart"))
        .is_some_and(|end| dart_inputs::WRITTEN.contains(&end))
}

/// Runs `generator` until its inputs are the same after a run as before it, and returns those. An edit during a run may have come too late for it, and the protocol
/// generator itself rewrites stale Skir numbers in its inputs.
fn run_on_settled_inputs(
    ctx: &Context,
    log: Option<&File>,
    generator: &Generator,
    current: &[Current],
) -> Result<Inputs> {
    let mut inputs = generator.inputs(ctx, current)?;
    for _ in 0..MAX_RUNS {
        generator.run(ctx, log, &inputs)?;
        let after = generator.inputs(ctx, current)?;
        if after.digest.hex() == inputs.digest.hex() {
            return Ok(inputs);
        }
        inputs = after;
    }
    bail!("its inputs changed during each of {MAX_RUNS} runs")
}

/// `generator`'s turn in this xtask. Threads of one xtask bring generators up to date at once
/// (each Cargo build of a stack the protocol, the stack's generators beside them); two runs of one
/// generator would write the same outputs.
fn turn(generator: &Generator) -> MutexGuard<'static, ()> {
    static TURNS: Mutex<BTreeMap<&str, &Mutex<()>>> = Mutex::new(BTreeMap::new());
    let turn: &'static Mutex<()> = TURNS
        .lock()
        .unwrap_or_else(PoisonError::into_inner)
        .entry(generator.name)
        .or_insert_with(|| Box::leak(Box::default()));
    // A generator that panicked left no run behind.
    turn.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Whether each of `generators` matches its stamp, given the output of those before it.
fn is_up_to_date_over(ctx: &Context, generators: &[&Generator]) -> Result<bool> {
    Ok(stale_over(ctx, generators)?.is_empty())
}

fn stale_over(ctx: &Context, generators: &[&Generator]) -> Result<BTreeSet<&'static str>> {
    let mut current = Vec::new();
    let mut stale = BTreeSet::new();
    for generator in generators {
        // What it builds on has to run first, which can change its inputs.
        if generator.needs.iter().any(|need| stale.contains(need)) {
            stale.insert(generator.name);
            continue;
        }
        match existing(ctx, None, generator, &current)? {
            Some(outputs) => current.push(Current { generator, outputs }),
            None => {
                stale.insert(generator.name);
            }
        }
    }
    Ok(stale)
}

/// The outputs `generator`'s stamp vouches for, or `None` when it is stale for `digest`.
fn recorded(ctx: &Context, generator: &Generator, digest: &Digest) -> Option<Vec<String>> {
    let entries = stamp(ctx, generator)
        .verify(&ctx.root, digest, &Environment::process())
        .ok()?;
    Some(
        entries
            .into_iter()
            .filter_map(|entry| match entry {
                Entry::File(file) => Some(file),
                Entry::Variable(_) => None,
            })
            .collect(),
    )
}

/// Writes `generator`'s stamp, the `digest` it ran on and the outputs it left, and returns those.
fn record(ctx: &Context, generator: &Generator, digest: &Digest) -> Result<Vec<Sum>> {
    let sums = generator.output_sums(ctx)?;
    stamp(ctx, generator).record(digest, &sums)?;
    Ok(sums)
}

/// The generators that run build_runner, by name.
fn built() -> Vec<&'static str> {
    GENERATORS
        .iter()
        .filter(|it| matches!(it.tool, Tool::BuildRunner(_)))
        .map(|it| it.name)
        .collect()
}

/// Generates what build_runner writes again, from nothing and for every library at once, and fails with
/// the files that differ from those here, which were put together from what was kept. Every other run
/// trusts the digests of [`crate::dart_inputs`]; this is what proves them, so the night runs it. For a
/// caller that holds the heavy turn and brought them up to date. Leaves the ones that were here.
pub fn compare_with_nothing_kept(ctx: &Context, log: &File) -> Result<()> {
    let differ = differing(ctx, Some(log), &GENERATORS.iter().collect::<Vec<_>>());
    step(ctx, Some(log), &built())?;
    let differ = differ?;
    if !differ.is_empty() {
        bail!(
            "from nothing, build_runner writes other files than the kept ones, so \
             xtask/src/dart_inputs.rs misses something that shapes them: {}",
            differ.join(", ")
        );
    }
    Ok(())
}

fn differing(ctx: &Context, log: Option<&File>, generators: &[&Generator]) -> Result<Vec<String>> {
    let mut differ = Vec::new();
    for generator in generators {
        let Tool::BuildRunner(package) = generator.tool else {
            continue;
        };
        let _turn = turn(generator);
        let sums = || -> Result<BTreeSet<(String, String)>> {
            Ok(generator
                .output_sums(ctx)?
                .iter()
                .filter_map(Sum::file)
                .map(|(file, sum)| (file.to_owned(), sum.to_owned()))
                .collect())
        };
        let before = sums()?;
        say(log, &format!("generate {} from nothing", generator.name))?;
        generator.take(ctx, &BTreeMap::new())?;
        build(ctx, log, package, None)?;
        let changed = before
            .symmetric_difference(&sums()?)
            .map(|(file, _)| file.clone())
            .collect::<BTreeSet<_>>();
        differ.extend(changed);
    }
    Ok(differ)
}

fn stamp(ctx: &Context, generator: &Generator) -> Stamp {
    Stamp::at(ctx.root.join(format!(
        ".xtask/generate/{}.stamp",
        generator.name.replace('/', "-")
    )))
}

/// What shapes a generator's output, each file as it was when it was read, once: its digest and that of
/// its libraries speak of the same files.
struct Inputs {
    /// Of the toolchain's version and the path and contents of every file, the Dart sources of a
    /// package by library.
    digest: Digest,
    /// The libraries build_runner writes for, each with a digest that also covers what shapes all of
    /// them. None for another tool.
    libraries: Vec<Library>,
}

impl Generator {
    /// Where worktrees share its output. The protocol generator stays out: it also installs the
    /// packages later steps run and rewrites tracked files, which a copy of its output would skip.
    fn shared(&self, ctx: &Context) -> Option<SharedSources> {
        if matches!(self.tool, Tool::Protocol) {
            return None;
        }
        let mut recipe = Digest::new();
        recipe.update(include_bytes!("generate.rs"));
        recipe.update(dart_inputs::READER.as_bytes());
        let folder = ctx.sources.as_ref()?;
        Some(SharedSources::at(folder, self.name, &recipe.hex()))
    }

    /// Leaves the files of `kept` as its only output.
    fn take(&self, ctx: &Context, kept: &BTreeMap<String, KeptLibrary>) -> Result<()> {
        for file in self.output_files(ctx)? {
            std::fs::remove_file(ctx.root.join(&file))
                .with_context(|| format!("cannot remove {file}"))?;
        }
        kept.values().try_for_each(|library| library.restore(ctx))
    }

    /// Runs build_runner for the libraries of `package` that no worktree kept the output of. The files
    /// of the others are sources to it like any other.
    fn run_builders(
        &self,
        ctx: &Context,
        log: Option<&File>,
        package: &str,
        libraries: &[Library],
    ) -> Result<()> {
        let kept = match self.shared(ctx) {
            Some(shared) => shared.find(&digests(libraries), wrote),
            None => BTreeMap::new(),
        };
        self.take(ctx, &kept)?;
        let missing: BTreeSet<&str> = libraries
            .iter()
            .filter(|library| !kept.contains_key(&library.file))
            .flat_map(|library| library.collects.iter().chain([&library.file]))
            .map(String::as_str)
            .collect();
        if missing.is_empty() {
            return Ok(());
        }
        say(
            log,
            &format!("{} of {} libraries", missing.len(), libraries.len()),
        )?;
        build(ctx, log, package, Some(&missing))
    }

    fn run(&self, ctx: &Context, log: Option<&File>, inputs: &Inputs) -> Result<()> {
        match self.tool {
            Tool::Protocol => {
                // Scripts stay off: no dependency needs an install script.
                let mut install = ctx.tool(
                    ".",
                    "bun",
                    &["install", "--frozen-lockfile", "--ignore-scripts"],
                );
                install.log_output(log)?.run()?;
                let mut generate = ctx.tool(".", "bun", &["services/protocol/generate.ts"]);
                generate.log_output(log)?.run()
            }
            Tool::BuildRunner(package) => self.run_builders(ctx, log, package, &inputs.libraries),
            Tool::SdkFixtures => {
                let mut write = ctx.tool(
                    "services",
                    "./gradlew",
                    &[":typewriter-api:writeSdkFixtures"],
                );
                write.log_output(log)?.run()?;
                let mut embed = ctx.tool(
                    ".",
                    "python3",
                    &[
                        "panel/testkit/tool/update_compiled_sdk_control_fixture.py",
                        "services/sdk/typewriter-api/build/fixtures/controls",
                    ],
                );
                embed.log_output(log)?.run()
            }
            Tool::ExampleRealm => {
                let mut write = ctx.tool(
                    "services",
                    "./gradlew",
                    &[":example-realm:writeExampleRealm"],
                );
                write.log_output(log)?.run()?;
                let mut embed = ctx.tool(
                    ".",
                    "python3",
                    &[
                        "panel/testkit/tool/embed_example_realm.py",
                        "services/testing/example-realm/build/example-realm",
                    ],
                );
                embed.log_output(log)?.run()
            }
            Tool::CreationFixtures => {
                let directory = ctx.root.join(CREATION_FIXTURES);
                let define = format!("--dart-define=CREATION_FIXTURE_DIR={}", directory.display());
                let mut write = ctx.tool(
                    "panel/testkit",
                    "flutter",
                    &["test", "tool/write_creation_fixtures.dart", &define],
                );
                write.log_output(log)?.run()
            }
            Tool::FrameVectors => {
                let output = ctx.root.join(FRAME_VECTORS);
                let output = output.to_string_lossy();
                let mut write = ctx.tool(
                    "backend",
                    "cargo",
                    &[
                        "run",
                        "--locked",
                        "--quiet",
                        "--package",
                        "wasmcloud-utils",
                        "--features",
                        "frame-vectors",
                        "--example",
                        "write_frame_vectors",
                        "--",
                        &output,
                    ],
                );
                write
                    .env("CARGO_TARGET_DIR", ctx.root.join(FRAME_VECTORS_TARGET))
                    .env("CARGO_PROFILE_DEV_DEBUG", "0");
                write.log_output(log)?.run()
            }
        }
    }

    /// Its inputs as they are now: the files Git lists, and what the generators it builds on, all in
    /// `current`, wrote among them.
    fn inputs(&self, ctx: &Context, current: &[Current]) -> Result<Inputs> {
        let mut digest = Digest::new();
        // Output differs between toolchain versions, and switching one in place keeps its path.
        let (program, args) = self.tool.version();
        digest.update(ctx.tool(".", program, args).output_text()?.as_bytes());
        let (dart, others) = self.input_files(ctx, current)?;
        for file in others {
            digest.update_file(&ctx.root, &file)?;
        }
        let mut libraries = self.libraries_among(ctx, &dart)?;
        for library in &mut libraries {
            let mut own = digest.clone();
            own.update(library.digest.as_bytes());
            library.digest = own.hex();
        }
        for library in &libraries {
            digest.update_named(&library.file, library.digest.as_bytes());
        }
        Ok(Inputs { digest, libraries })
    }

    fn libraries_among(&self, ctx: &Context, dart: &BTreeSet<String>) -> Result<Vec<Library>> {
        let Tool::BuildRunner(package) = self.tool else {
            return Ok(Vec::new());
        };
        let in_package = self.package_files(ctx, package)?;
        let build_yaml = format!("{package}/build.yaml");
        let texts = Texts::read(&ctx.root, dart.union(&in_package).chain([&build_yaml]))?;
        let mut read = Digest::new();
        read.update(dart_inputs::READER.as_bytes());
        for (file, text) in texts.iter() {
            read.update_named(file, text.as_bytes());
        }
        // Following every name takes seconds, and most often nothing changed since the last time.
        let known = ctx.root.join(format!(
            ".xtask/generate/{}.libraries.json",
            package.replace('/', "-")
        ));
        if let Some((_, libraries)) = std::fs::read(&known)
            .ok()
            .and_then(|it| serde_json::from_slice::<(String, Vec<Library>)>(&it).ok())
            .filter(|(digest, _)| *digest == read.hex())
        {
            return Ok(libraries);
        }
        let built = |file: &str| self.writes_beside(file);
        dart_inputs::refuse_overlooked(&texts, &in_package, built, &build_yaml)?;
        let libraries = dart_inputs::libraries(&texts, dart, built)?;
        std::fs::create_dir_all(ctx.root.join(".xtask/generate"))?;
        std::fs::write(&known, serde_json::to_vec(&(read.hex(), &libraries))?)
            .with_context(|| format!("cannot write {}", known.display()))?;
        Ok(libraries)
    }

    /// The files its digest covers: the Dart sources build_runner reads, which count by library, and
    /// those that count whole.
    fn input_files(
        &self,
        ctx: &Context,
        current: &[Current],
    ) -> Result<(BTreeSet<String>, BTreeSet<String>)> {
        let mut files: BTreeSet<String> = listed(ctx, self.inputs, Listing::Inputs)?
            .into_iter()
            // Git still lists a tracked file that was deleted and not staged.
            .filter(|file| !is_generator_file(file) && ctx.root.join(file).exists())
            .collect();
        let mut needs = self.needs.to_vec();
        for upstream in current.iter().rev() {
            if needs.contains(&upstream.generator.name) {
                needs.extend(upstream.generator.needs);
                files.extend(
                    upstream
                        .outputs
                        .iter()
                        .filter(|file| self.reads(file))
                        .cloned(),
                );
            }
        }
        let by_library = matches!(self.tool, Tool::BuildRunner(_));
        Ok(files
            .into_iter()
            .partition(|file| by_library && file.ends_with(".dart")))
    }

    /// Whether `file`, which Git ignores in one of its output folders, is its own. The panel's Skir types
    /// lie among what build_runner writes, which does not follow every change to them, so taking those
    /// along would bring back an old protocol.
    fn generates(&self, file: &str) -> bool {
        match self.tool {
            Tool::BuildRunner(_) => is_built(file),
            _ => is_generated(file),
        }
    }

    /// Whether build_runner looks at `file` for annotations: its output lands beside its input.
    fn writes_beside(&self, file: &str) -> bool {
        self.outputs.iter().any(|output| lies_in(output, file))
    }

    /// The Dart sources of `package`, its tests and tools too.
    fn package_files(&self, ctx: &Context, package: &str) -> Result<BTreeSet<String>> {
        // A package can hold others, such as the testkit in the panel.
        let nested = |file: &str| {
            GENERATORS.iter().any(|it| match it.tool {
                Tool::BuildRunner(other) => {
                    other != package && lies_in(package, other) && lies_in(other, file)
                }
                _ => false,
            })
        };
        Ok(listed(ctx, &[package], Listing::Inputs)?
            .into_iter()
            .filter(|file| file.ends_with(".dart") && !nested(file) && ctx.root.join(file).exists())
            .collect())
    }

    /// Whether `file`, root relative, is among the inputs that shape its output.
    fn reads(&self, file: &str) -> bool {
        self.inputs.iter().any(|input| lies_in(input, file))
    }

    /// Its output with the sha256 each file has now.
    fn output_sums(&self, ctx: &Context) -> Result<Vec<Sum>> {
        let env = Environment::process();
        self.output_files(ctx)?
            .into_iter()
            .map(|file| Entry::File(file).sum(&ctx.root, &env))
            .collect()
    }

    /// The generated files below the output directories, relative to the repository root.
    fn output_files(&self, ctx: &Context) -> Result<Vec<String>> {
        let mut files: Vec<String> = listed(ctx, self.outputs, Listing::Ignored)?
            .into_iter()
            .filter(|file| self.generates(file))
            .collect();
        files.extend(
            self.files
                .iter()
                .filter(|file| ctx.root.join(file).is_file())
                .map(|file| (*file).to_owned()),
        );
        files.sort();
        files.dedup();
        Ok(files)
    }
}

/// Whether `file`, root relative, is `path` or lies below it, where a `*` component of `path` matches
/// any one component, as Git lists the inputs.
fn lies_in(path: &str, file: &str) -> bool {
    let mut file = file.split('/');
    path.split('/').all(|component| {
        file.next()
            .is_some_and(|it| component == "*" || component == it)
    })
}

/// Runs build_runner in `package`, for the libraries `only`, root relative, or for every one.
fn build(
    ctx: &Context,
    log: Option<&File>,
    package: &str,
    only: Option<&BTreeSet<&str>>,
) -> Result<()> {
    // It remembers what it wrote before and would remove the files that are now sources.
    let state = ctx.root.join(package).join(".dart_tool/build");
    for file in ["asset_graph.json", "generated"] {
        let file = state.join(file);
        let removed = if file.is_dir() {
            std::fs::remove_dir_all(&file)
        } else {
            std::fs::remove_file(&file)
        };
        if let Err(error) = removed
            && error.kind() != std::io::ErrorKind::NotFound
        {
            return Err(error).with_context(|| format!("cannot remove {}", file.display()));
        }
    }
    let mut run = ctx.tool(package, "dart", &["run", "build_runner", "build"]);
    let Some(only) = only else {
        return run.log_output(log)?.run();
    };
    let folder = format!("{package}/");
    let only: Vec<&str> = only
        .iter()
        .map(|file| file.strip_prefix(&folder).unwrap_or(file))
        .collect();
    let config = std::fs::read_to_string(ctx.root.join(package).join("build.yaml"))?;
    let path = ctx
        .root
        .join(package)
        .join(format!("build.{MISSING_CONFIG}.yaml"));
    std::fs::write(&path, only_for(&config, &only)?)?;
    run.args(["--config", MISSING_CONFIG]);
    let ran = run.log_output(log).and_then(|it| it.run());
    std::fs::remove_file(&path)?;
    ran
}

/// The build_runner configuration for the libraries nobody has the output of, there while it runs.
const MISSING_CONFIG: &str = "missing";

/// `config`, a package's `build.yaml`, with every builder in it only for `files`, package relative.
fn only_for(config: &str, files: &[&str]) -> Result<String> {
    const BUILDERS: &str = "    builders:\n";
    const OPTIONS: &str = "        options:\n";
    if config.matches(BUILDERS).count() != 1 || !config.contains(OPTIONS) {
        bail!("its build.yaml names no builders with options to limit to some libraries");
    }
    let files: Vec<String> = files.iter().map(|file| format!("{file:?}")).collect();
    let only = format!("        generate_for: [{}]\n", files.join(", "));
    Ok(config
        .replace(OPTIONS, &format!("{only}{OPTIONS}"))
        // It joins what the others leave, and would claim the files of every library.
        .replace(
            BUILDERS,
            &format!("{BUILDERS}      source_gen:combining_builder:\n{only}"),
        ))
}

/// Generator output by convention: Skir writes into `skirout` directories, and build_runner beside its
/// sources.
fn is_generated(relative: &str) -> bool {
    relative.split('/').any(|component| component == "skirout") || is_built(relative)
}

fn is_built(relative: &str) -> bool {
    dart_inputs::WRITTEN
        .iter()
        .any(|end| relative.ends_with(end))
}

/// Whether a generator writes `relative` as one of its `files`. Such a file is an input only of the
/// generators that build on its writer: digesting it would rerun an earlier generator whose inputs
/// contain it, such as the protocol generator reading `skir-src`, after every later generator
/// writes there.
fn is_generator_file(relative: &str) -> bool {
    GENERATORS
        .iter()
        .any(|generator| generator.files.contains(&relative))
}

fn say(log: Option<&File>, line: &str) -> Result<()> {
    use std::io::Write as _;
    match log {
        Some(mut log) => writeln!(log, "$ {line}")?,
        None => eprintln!("{line}"),
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    use std::path::PathBuf;

    use crate::stack::spec::{Build, Generation, GradleBuild, How};
    use crate::test_support::{TempRoot, fake_gradlew, fake_tool, refusal};

    /// The SDK fixtures generator, building on no other.
    const SDK_FIXTURES: Generator = Generator {
        name: "sdk-fixtures",
        needs: &[],
        inputs: &["services/sdk"],
        outputs: &[],
        files: &[],
        tool: Tool::SdkFixtures,
    };

    #[test]
    fn a_generators_gradle_run_and_the_stacks_gradle_build_take_turns() {
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        // Fails when another Gradle run is inside it.
        fake_gradlew(
            &root,
            "mkdir ../gradle-running 2>/dev/null || { echo 'two Gradle runs at once' >&2; exit 3; }\n\
             sleep 1\n\
             rmdir ../gradle-running\n\
             touch ../loader\n",
        );
        root.write(
            "panel/testkit/tool/update_compiled_sdk_control_fixture.py",
            "",
        );
        static REALM_HOST: Build<PathBuf> = Build {
            name: "realm host",
            how: How::Gradle(|ctx| GradleBuild {
                tasks: vec![":loader:installDist".to_owned()],
                properties: Vec::new(),
                artifacts: ctx.root.join("loader"),
            }),
        };
        let generation = Generation {
            before: Box::new(|| Ok(())),
            beside: Box::new(|| bring_up_to_date(&root.ctx, None, &[&SDK_FIXTURES], Lock::Held)),
        };
        crate::stack::spec::build(&root.ctx, &[&REALM_HOST], generation).unwrap();
        assert!(is_up_to_date_over(&root.ctx, &[&SDK_FIXTURES]).unwrap());
    }

    #[test]
    fn a_generator_two_threads_bring_up_to_date_at_once_runs_once() {
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        fake_gradlew(&root, "sleep 0.5\necho >> ../gradle-runs\n");
        root.write(
            "panel/testkit/tool/update_compiled_sdk_control_fixture.py",
            "",
        );
        std::thread::scope(|scope| {
            let threads: Vec<_> = (0..2)
                .map(|_| {
                    scope.spawn(|| bring_up_to_date(&root.ctx, None, &[&SDK_FIXTURES], Lock::Held))
                })
                .collect();
            for thread in threads {
                thread.join().unwrap().unwrap();
            }
        });
        let runs = std::fs::read_to_string(root.path("gradle-runs")).unwrap();
        assert_eq!(runs.lines().count(), 1);
    }

    #[test]
    fn a_failed_generator_is_named() {
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        // No services/gradlew to run.
        assert_eq!(
            refusal(bring_up_to_date(
                &root.ctx,
                None,
                &[&SDK_FIXTURES],
                Lock::Held
            )),
            "cannot generate sdk-fixtures"
        );
    }

    #[test]
    fn the_panel_app_generates_only_what_the_app_and_its_drives_compile_against() {
        let names = selection(&PANEL_APP)
            .unwrap()
            .iter()
            .map(|it| it.name)
            .collect::<Vec<_>>();
        assert_eq!(
            names,
            [
                "protocol",
                "panel",
                "sdk-fixtures",
                "example-realm",
                "panel/testkit"
            ]
        );
    }

    #[test]
    fn the_kotlin_steps_generate_without_flutter_and_the_example_realm() {
        let names = selection(&crate::graph::sources(&[
            crate::graph::Area::Services,
            crate::graph::Area::RealmScale,
        ]))
        .unwrap()
        .iter()
        .map(|it| it.name)
        .collect::<Vec<_>>();
        assert_eq!(names, ["protocol", "sdk-fixtures", "frame-vectors"]);
    }

    #[test]
    fn a_selection_runs_the_generators_it_names_and_those_they_build_on_and_no_others() {
        let names =
            |generators: &[&Generator]| generators.iter().map(|it| it.name).collect::<Vec<_>>();
        assert_eq!(names(&selection(&["protocol"]).unwrap()), ["protocol"]);
        // The backend compiles the Skir types and compares the frame vectors; no Flutter runs.
        assert_eq!(
            names(&selection(&["frame-vectors"]).unwrap()),
            ["protocol", "frame-vectors"]
        );
        assert_eq!(
            names(&selection(&["panel/widgetbook"]).unwrap()),
            [
                "protocol",
                "panel",
                "sdk-fixtures",
                "example-realm",
                "panel/testkit",
                "panel/widgetbook"
            ]
        );
        assert_eq!(
            names(&selection(&ALL).unwrap()),
            names(&GENERATORS.iter().collect::<Vec<_>>())
        );
        assert!(selection(&["panel/missing"]).is_err());
    }

    #[test]
    fn every_generator_builds_only_on_generators_listed_before_it() {
        for (index, generator) in GENERATORS.iter().enumerate() {
            for need in generator.needs {
                assert!(
                    GENERATORS[..index].iter().any(|it| it.name == *need),
                    "{} needs {need}, which is not listed before it",
                    generator.name
                );
            }
        }
    }

    /// How often [`fake_gradlew`] scripts that append to `gradle-runs` ran.
    fn gradle_runs(root: &TempRoot) -> usize {
        std::fs::read_to_string(root.path("gradle-runs"))
            .unwrap()
            .lines()
            .count()
    }

    #[test]
    fn a_generator_runs_again_only_when_the_output_it_reads_changed() {
        const FIRST: Generator = Generator {
            name: "first",
            inputs: &["first"],
            files: &["read/first.txt", "unread/first.txt"],
            ..SDK_FIXTURES
        };
        const SECOND: Generator = Generator {
            name: "second",
            needs: &["first"],
            inputs: &["read"],
            ..SDK_FIXTURES
        };
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        fake_gradlew(
            &root,
            "mkdir -p ../read ../unread\n\
             cp ../first/read.txt ../read/first.txt\n\
             cp ../first/unread.txt ../unread/first.txt\n\
             echo >> ../gradle-runs\n",
        );
        root.write(
            "panel/testkit/tool/update_compiled_sdk_control_fixture.py",
            "",
        );
        for file in ["read.txt", "unread.txt", "comment.txt"] {
            root.write(&format!("first/{file}"), "");
        }
        let all = [&FIRST, &SECOND];
        let runs_after_editing = |file: &str| {
            let before = gradle_runs(&root);
            root.write(file, "edited");
            assert!(!is_up_to_date_over(&root.ctx, &all).unwrap(), "{file}");
            bring_up_to_date(&root.ctx, None, &all, Lock::Held).unwrap();
            assert!(is_up_to_date_over(&root.ctx, &all).unwrap(), "{file}");
            gradle_runs(&root) - before
        };
        bring_up_to_date(&root.ctx, None, &all, Lock::Held).unwrap();
        assert_eq!(gradle_runs(&root), 2);

        // The first runs again and writes what it wrote before, or changes only what the second
        // does not read.
        assert_eq!(runs_after_editing("first/comment.txt"), 1);
        assert_eq!(runs_after_editing("first/unread.txt"), 1);
        assert_eq!(runs_after_editing("first/read.txt"), 2);
        // An output that went missing comes back as it was, so the second stands.
        std::fs::remove_file(root.path("read/first.txt")).unwrap();
        assert!(!is_up_to_date_over(&root.ctx, &all).unwrap());
        let before = gradle_runs(&root);
        bring_up_to_date(&root.ctx, None, &all, Lock::Held).unwrap();
        assert_eq!(gradle_runs(&root) - before, 1);
    }

    #[test]
    fn an_input_edited_while_its_generator_runs_makes_it_run_again() {
        const COPY: Generator = Generator {
            inputs: &["source"],
            files: &["copy.txt"],
            ..SDK_FIXTURES
        };
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        fake_gradlew(
            &root,
            "cp ../source/input.txt ../copy.txt\n\
             [ -e ../edited ] || { touch ../edited; printf new > ../source/input.txt; }\n",
        );
        root.write(
            "panel/testkit/tool/update_compiled_sdk_control_fixture.py",
            "",
        );
        root.write("source/input.txt", "old");
        bring_up_to_date(&root.ctx, None, &[&COPY], Lock::Held).unwrap();
        assert_eq!(
            std::fs::read_to_string(root.path("copy.txt")).unwrap(),
            "new"
        );
    }

    /// The modules whose code the writer in `writer` runs or is compiled with, as the build
    /// scripts declare them: `project(":name")` and the imprint build's `imprint-<folder>`, without
    /// those only tests use. `fixtures` names the modules whose test fixtures the writer uses.
    fn writer_modules(writer: &str, fixtures: &[&str]) -> Vec<String> {
        let services = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../services");
        let read = |file: String| std::fs::read_to_string(services.join(file)).unwrap();
        let settings = read("settings.gradle.kts".to_owned());
        let folder = |module: &str| {
            if let Some(folder) = module.strip_prefix("imprint-") {
                return format!("imprint/{folder}");
            }
            let (_, rest) = settings
                .split_once(&format!("includeProject(\"{module}\", \""))
                .unwrap_or_else(|| panic!("no module {module}"));
            rest.split('"').next().unwrap().to_owned()
        };
        let fixtures = fixtures.iter().map(|it| folder(it)).collect::<Vec<_>>();
        let mut modules = vec![folder(writer)];
        let mut next = 0;
        while let Some(module) = modules.get(next).cloned() {
            next += 1;
            for line in read(format!("{module}/build.gradle.kts")).lines() {
                let line = line.trim();
                let configuration = line.split('(').next().unwrap();
                if configuration.contains("estImplementation")
                    || (line.starts_with("testFixtures") && !fixtures.contains(&module))
                {
                    continue;
                }
                let dependency = if let Some((_, rest)) = line.split_once("project(\":") {
                    folder(rest.split('"').next().unwrap())
                } else if let Some((_, rest)) = line.split_once("\"com.typewritermc:imprint-") {
                    format!("imprint/{}", rest.split('"').next().unwrap())
                } else {
                    continue;
                };
                if !modules.contains(&dependency) {
                    modules.push(dependency);
                }
            }
        }
        modules
    }

    #[test]
    fn the_sdk_fixtures_read_every_module_their_writer_is_built_from() {
        let fixtures = named("sdk-fixtures").unwrap();
        let modules = writer_modules("typewriter-api", &["typewriter-api"]);
        assert!(modules.contains(&"sdk/typewriter-codegen".to_owned()));
        for module in modules {
            for file in ["build.gradle.kts", "src/main/kotlin/A.kt"] {
                let file = format!("services/{module}/{file}");
                assert!(fixtures.reads(&file), "{file}");
            }
        }
        assert!(!fixtures.reads("services/sdk/typewriter-api/src/test/kotlin/ATest.kt"));
    }

    #[test]
    fn the_example_realm_reads_every_module_its_writer_and_artifacts_are_built_from() {
        let example = named("example-realm").unwrap();
        let modules = writer_modules("example-realm", &["realm", "typewriter-api"]);
        assert!(modules.contains(&"extensions/basic".to_owned()));
        assert!(modules.contains(&"runtime/realm".to_owned()));
        assert!(modules.contains(&"extensions/conformance".to_owned()));
        let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("..");
        for module in modules {
            let build = format!("services/{module}/build.gradle.kts");
            assert!(example.reads(&build), "{build}");
            // A module of artifacts keeps its code in source parts instead of `main`.
            let sources = root.join(format!("services/{module}/src"));
            for part in std::fs::read_dir(sources).into_iter().flatten() {
                let part = part.unwrap().file_name().into_string().unwrap();
                if part.to_lowercase().contains("test") {
                    continue;
                }
                let file = format!("services/{module}/src/{part}/kotlin/A.kt");
                assert!(example.reads(&file), "{file}");
            }
        }
        // The creation fixtures write here, and they are built on the testkit this feeds.
        assert!(!example.reads("services/runtime/realm/src/test/resources/creation/a.json"));
    }

    /// Output a generator needs but does not list among its inputs would never make it run again.
    #[test]
    fn every_generator_reads_output_of_each_generator_it_needs() {
        for generator in GENERATORS {
            for need in generator.needs {
                let need = named(need).unwrap();
                assert!(
                    need.files.iter().any(|file| generator.reads(file))
                        || need
                            .outputs
                            .iter()
                            .any(|folder| { generator.reads(&format!("{folder}/generated")) }),
                    "{} reads nothing {} writes",
                    generator.name,
                    need.name
                );
            }
        }
    }

    #[test]
    fn a_generator_reads_its_inputs_as_git_lists_them() {
        // The same listing as a Cargo build's: an untracked file counts, an ignored one does not.
        const ONE: &[&Generator] = &[&Generator {
            name: "one",
            needs: &[],
            inputs: &["skir-src", "backend/*/deploy"],
            outputs: &[],
            files: &[],
            tool: Tool::FrameVectors,
        }];
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        root.write(".gitignore", "*.log\nnode_modules/\n");
        root.write("skir-src/protocol.skir", "struct One {}");
        root.write("backend/database/deploy/base.yaml", "kind: One");
        let digest = ONE[0].inputs(&root.ctx, &[]).unwrap().digest;
        record(&root.ctx, ONE[0], &digest).unwrap();

        for file in [
            "skir-src/notes.log",
            "skir-src/node_modules/x.js",
            "backend/x/deploy.log",
        ] {
            root.write(file, "ignored");
            assert!(
                is_up_to_date_over(&root.ctx, ONE).unwrap(),
                "after writing {file}"
            );
        }
        for file in ["skir-src/new.skir", "backend/database/deploy/new.yaml"] {
            root.write(file, "untracked");
            assert!(
                !is_up_to_date_over(&root.ctx, ONE).unwrap(),
                "after writing {file}"
            );
        }
    }

    #[test]
    fn an_input_deleted_but_not_staged_makes_its_generator_stale() {
        const ONE: &[&Generator] = &[&Generator {
            inputs: &["source"],
            ..SDK_FIXTURES
        }];
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        root.write("source/kept.txt", "");
        root.write("source/deleted.txt", "");
        root.git(&["add", "source"]);
        record(
            &root.ctx,
            ONE[0],
            &ONE[0].inputs(&root.ctx, &[]).unwrap().digest,
        )
        .unwrap();
        std::fs::remove_file(root.path("source/deleted.txt")).unwrap();
        assert!(!is_up_to_date_over(&root.ctx, ONE).unwrap());
    }

    /// The panel's generator, building on no other.
    const PANEL: Generator = build_runner(
        "panel",
        &[],
        &["panel/lib", "panel/build.yaml"],
        &["panel/lib"],
    );

    /// A package of two models and a widget, with a folder to keep what is generated.
    fn panel() -> TempRoot {
        let mut root = TempRoot::new();
        root.ctx.sources = Some(root.path("kept"));
        root.git(&["init", "--quiet"]);
        root.write(".gitignore", "*.freezed.dart\n/kept\n/.xtask\n/asked\n");
        root.write(
            "panel/build.yaml",
            "targets:\n  $default:\n    builders:\n      freezed:\n        options:\n          \
             run_only_if_triggered: true\ntriggers:\n  freezed:freezed:\n    - annotation freezed\n",
        );
        root.write("panel/lib/one.dart", "@freezed\nclass One {}\n");
        root.write("panel/lib/two.dart", "@freezed\nclass Two {}\n");
        root.write("panel/lib/card.dart", "int size() => 1;\n");
        // build_runner, whose output is a copy of the library. Without a configuration that names
        // some libraries it writes for every one.
        fake_tool(
            &mut root,
            "dart",
            r#"[ "$1" = --version ] && exit
if [ "$4" = --config ]; then
  asked=$(sed -n 's/.*generate_for: \[\(.*\)\]/\1/p' "build.$5.yaml" | tail -n 1 | tr -d '",')
else
  asked=$(grep -l '^@freezed' lib/*.dart | grep -v freezed.dart)
fi
for file in $asked; do
  echo "$file" >> ../asked
  cp "$file" "${file%.dart}.freezed.dart"
done
"#,
        );
        root
    }

    /// Generates the package in `root`, and returns the libraries build_runner was asked for.
    fn asked(root: &TempRoot) -> Vec<String> {
        let log = root.path("asked");
        std::fs::write(&log, "").unwrap();
        bring_up_to_date(&root.ctx, None, &[&PANEL], Lock::Held).unwrap();
        std::fs::read_to_string(&log)
            .unwrap()
            .lines()
            .map(str::to_owned)
            .collect()
    }

    fn read(root: &TempRoot, file: &str) -> String {
        std::fs::read_to_string(root.path(file)).unwrap()
    }

    #[test]
    fn build_runner_is_asked_only_for_the_libraries_nobody_has() {
        let root = panel();
        assert_eq!(asked(&root), ["lib/one.dart", "lib/two.dart"]);

        root.write("panel/lib/card.dart", "int size() => 2;\n");
        assert_eq!(asked(&root), [""; 0]);

        // The other one comes back as it was kept, whatever is there now.
        let one = "@freezed\nclass One { int? size; }\n";
        root.write("panel/lib/one.dart", one);
        root.write("panel/lib/two.freezed.dart", "edited by hand");
        assert_eq!(asked(&root), ["lib/one.dart"]);
        assert_eq!(read(&root, "panel/lib/one.freezed.dart"), one);
        assert_eq!(
            read(&root, "panel/lib/two.freezed.dart"),
            read(&root, "panel/lib/two.dart")
        );
        assert!(!root.path("panel/build.missing.yaml").exists());

        // What was written for a library that is gone goes too.
        std::fs::remove_file(root.path("panel/lib/two.dart")).unwrap();
        assert_eq!(asked(&root), [""; 0]);
        assert_eq!(
            PANEL.output_files(&root.ctx).unwrap(),
            ["panel/lib/one.freezed.dart"]
        );
    }

    #[test]
    fn an_edit_after_a_run_never_gets_what_was_written_before_it() {
        let root = panel();
        let inputs = run_on_settled_inputs(&root.ctx, None, &PANEL, &[]).unwrap();
        let outputs = record(&root.ctx, &PANEL, &inputs.digest).unwrap();
        let edited = "@freezed\nclass One { int? size; }\n";
        root.write("panel/lib/one.dart", edited);
        keep(&root.ctx, &PANEL, &inputs, &outputs).unwrap();

        assert_eq!(asked(&root), ["lib/one.dart"]);
        assert_eq!(read(&root, "panel/lib/one.freezed.dart"), edited);
    }

    #[test]
    fn output_that_changed_after_its_run_is_not_kept() {
        let root = panel();
        let inputs = run_on_settled_inputs(&root.ctx, None, &PANEL, &[]).unwrap();
        let outputs = record(&root.ctx, &PANEL, &inputs.digest).unwrap();
        root.write("panel/lib/one.freezed.dart", "of another run");
        let refused = refusal(keep(&root.ctx, &PANEL, &inputs, &outputs));
        assert!(refused.contains("panel/lib/one.freezed.dart"), "{refused}");

        assert_eq!(asked(&root), ["lib/one.dart", "lib/two.dart"]);
    }

    #[test]
    fn kept_output_that_build_runner_would_not_write_any_more_is_named() {
        let root = panel();
        asked(&root);
        assert_eq!(differing(&root.ctx, None, &[&PANEL]).unwrap(), [""; 0]);

        // As when something shapes it that the digests do not cover.
        root.write("panel/lib/two.freezed.dart", "of another time");
        root.write("panel/lib/gone.freezed.dart", "of a library that is gone");
        assert_eq!(
            differing(&root.ctx, None, &[&PANEL]).unwrap(),
            ["panel/lib/gone.freezed.dart", "panel/lib/two.freezed.dart"]
        );
    }

    #[test]
    fn a_file_that_does_not_parse_is_named_and_loses_no_output() {
        // The annotation in it is one nobody can see any more.
        let root = panel();
        asked(&root);
        root.write(
            "panel/lib/one.dart",
            "class A {\n@freezed\nclass One ] {}\n",
        );
        let refused = bring_up_to_date(&root.ctx, None, &[&PANEL], Lock::Held);
        assert!(refusal(refused).contains("panel/lib/one.dart does not parse"));
        assert!(root.path("panel/lib/one.freezed.dart").exists());
    }

    fn dart_files(root: &TempRoot) -> BTreeSet<String> {
        PANEL.input_files(&root.ctx, &[]).unwrap().0
    }

    #[test]
    fn an_annotated_file_outside_what_is_generated_is_refused() {
        // Nobody waits for sources that never come.
        let root = panel();
        root.write("panel/test/fake.dart", "@freezed\nclass Fake {}\n");
        let refused = PANEL.libraries_among(&root.ctx, &dart_files(&root));
        assert!(refusal(refused).contains("panel/test/fake.dart uses @freezed"));
    }

    #[test]
    fn a_run_for_some_libraries_limits_every_builder_of_each_package() {
        for generator in GENERATORS {
            let Tool::BuildRunner(package) = generator.tool else {
                continue;
            };
            let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("..");
            let config = std::fs::read_to_string(root.join(package).join("build.yaml")).unwrap();
            let limited = only_for(&config, &["lib/a.dart", "lib/b.dart"]).unwrap();
            let builders = config.matches("run_only_if_triggered: true").count();
            assert!(builders > 0, "{package}");
            assert_eq!(
                limited
                    .matches("        generate_for: [\"lib/a.dart\", \"lib/b.dart\"]\n")
                    .count(),
                builders + 1,
                "{package}"
            );
        }
    }

    #[test]
    fn generated_outputs_and_hand_written_inputs_are_told_apart() {
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        root.write(".gitignore", "*.g.dart\nskirout/\n");
        for file in [
            "panel/lib/model.dart",
            "panel/lib/model.g.dart",
            "panel/lib/skirout/types.dart",
            "panel/cache.g.dart",
        ] {
            root.write(file, "");
        }
        let build_runner = build_runner("panel", &[], &["panel/lib"], &["panel/lib"]);
        let skir = Generator {
            outputs: &["panel/lib/skirout"],
            ..SDK_FIXTURES
        };
        assert_eq!(
            build_runner.output_files(&root.ctx).unwrap(),
            ["panel/lib/model.g.dart"]
        );
        assert_eq!(
            skir.output_files(&root.ctx).unwrap(),
            ["panel/lib/skirout/types.dart"]
        );
    }
}

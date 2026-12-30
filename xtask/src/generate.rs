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
//! A check names only the generators whose output it reads, so a backend check never waits for
//! Flutter.

use std::collections::{BTreeMap, BTreeSet};
use std::fs::File;
use std::sync::{Mutex, MutexGuard, PoisonError};
use std::time::Instant;

use anyhow::{Context as _, Result, bail};

use crate::digest::{Digest, Entry, Environment, Listing, Stamp, listed};
use crate::lock::{self, HeavyLock};
use crate::shared_sources::SharedSources;
use crate::{CommandExt, Context};

pub const DESCRIBE: &str = "cargo xtask generate: bun services/protocol/generate.ts, dart run \
                            build_runner build in panel, ./gradlew \
                            :typewriter-api:writeSdkFixtures, ./gradlew \
                            :example-realm:writeExampleRealm, build_runner in panel/testkit, \
                            flutter test \
                            tool/write_creation_fixtures.dart in panel/testkit, then build_runner \
                            in panel/widgetbook, then the write_frame_vectors example in \
                            backend/wasmcloud-utils, each only when its inputs changed or its \
                            output is missing";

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
/// while this one holds only the writer's dependencies, built without debug info: under a GB, so
/// CI can cache it (`frame-vectors` in .github/actions/devenv).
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
/// Takes the heavy lock before the first generator that has to run, so a run with nothing stale
/// never queues behind another build.
pub fn generate(ctx: &Context, names: &[&str]) -> Result<()> {
    bring_up_to_date(ctx, None, &selection(names)?, Lock::BeforeFirstRun)
}

/// What the panel app and its end to end drives compile against: the Skir and build_runner
/// sources of the panel and of the testkit the drives import, and what they build on. The
/// creation fixtures, the widgetbook and the frame vectors feed other suites only.
pub const PANEL_APP: [&str; 1] = ["panel/testkit"];

/// Brings only the protocol's generated sources up to date: the Skir types the services and the
/// backend compile against, all the game suite needs. Takes the heavy lock as [`generate`] does.
pub fn protocol(ctx: &Context) -> Result<()> {
    generate(ctx, &["protocol"])
}

/// The protocol's generated sources, root relative, which the backend's Cargo builds compile
/// against although Git ignores them.
pub fn protocol_files(ctx: &Context) -> Result<Vec<String>> {
    named("protocol")?.output_files(ctx)
}

/// The generators `names` and those they build on, with output in `log`, or on the terminal, for
/// a caller that already holds the heavy lock: the graph's heavy step, a Cargo build, a stack's
/// builds.
pub fn step(ctx: &Context, log: Option<&File>, names: &[&str]) -> Result<()> {
    bring_up_to_date(ctx, log, &selection(names)?, Lock::Held)
}

/// Whether the generators `names` and those they build on are current, after taking what other
/// worktrees generated from the same inputs, so [`step`] would run nothing.
pub fn is_up_to_date(ctx: &Context, names: &[&str]) -> Result<bool> {
    is_up_to_date_over(ctx, &selection(names)?)
}

/// Those of the generators `names` and of those they build on whose output is not current, after
/// taking what other worktrees generated.
pub fn stale(ctx: &Context, names: &[&str]) -> Result<BTreeSet<&'static str>> {
    stale_over(ctx, &selection(names)?)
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

/// Who holds the heavy lock while generators run.
enum Lock {
    /// The caller does: the graph's heavy step.
    Held,
    /// Taken before the first generator that has to run.
    BeforeFirstRun,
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
    let mut held = None;
    for generator in generators {
        // Held until the generator is stamped, so a thread that finds it stale meanwhile waits
        // and then finds it current.
        let _turn = turn(generator);
        if let Some(outputs) = existing(ctx, log, generator, &current)? {
            current.push(Current { generator, outputs });
            continue;
        }
        if matches!(lock, Lock::BeforeFirstRun) && held.is_none() {
            let turn = held.insert(HeavyLock::acquire("generate")?);
            // Holds until every generator is done, so a run that stops early counts as failed.
            turn.record_outcome(false);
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
        let digest = run_on_settled_inputs(ctx, log, generator, &current)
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
        let outputs = record(ctx, generator, &digest)?;
        // A machine without room for the copy still has its own sources.
        if let Some(shared) = generator.shared(ctx)
            && let Err(error) = shared.keep(ctx, &digest.hex(), &outputs)
        {
            say(
                log,
                &format!("other worktrees cannot reuse {}: {error:#}", generator.name),
            )?;
        }
        current.push(Current { generator, outputs });
    }
    if let Some(turn) = &mut held {
        turn.record_outcome(true);
    }
    Ok(())
}

/// The output of `generator` for its inputs as they are now, when this worktree has it or can take
/// it from another one.
fn existing(
    ctx: &Context,
    log: Option<&File>,
    generator: &Generator,
    current: &[Current],
) -> Result<Option<Vec<String>>> {
    let digest = generator.digest(ctx, current)?;
    if let Some(outputs) = recorded(ctx, generator, &digest) {
        return Ok(Some(outputs));
    }
    if !restored(ctx, generator, &digest)? {
        return Ok(None);
    }
    say(log, &format!("restored {}", generator.name))?;
    record(ctx, generator, &digest).map(Some)
}

/// Replaces the output of `generator` by what a worktree with the same inputs generated, when there
/// is such output.
fn restored(ctx: &Context, generator: &Generator, digest: &Digest) -> Result<bool> {
    match generator.shared(ctx) {
        Some(shared) => shared.restore(ctx, &digest.hex(), &generator.output_files(ctx)?),
        None => Ok(false),
    }
}

/// Runs `generator` until its inputs are the same after a run as before it, and returns their
/// digest. An edit during a run may have come too late for it, and the protocol
/// generator itself rewrites stale Skir numbers in its inputs.
fn run_on_settled_inputs(
    ctx: &Context,
    log: Option<&File>,
    generator: &Generator,
    current: &[Current],
) -> Result<Digest> {
    let mut digest = generator.digest(ctx, current)?;
    for _ in 0..MAX_RUNS {
        generator.run(ctx, log)?;
        let after = generator.digest(ctx, current)?;
        if after.hex() == digest.hex() {
            return Ok(digest);
        }
        digest = after;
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
fn record(ctx: &Context, generator: &Generator, digest: &Digest) -> Result<Vec<String>> {
    let env = Environment::process();
    let outputs = generator.output_files(ctx)?;
    let sums = outputs
        .iter()
        .map(|file| Entry::File(file.clone()).sum(&ctx.root, &env))
        .collect::<Result<Vec<_>>>()?;
    stamp(ctx, generator).record(digest, &sums)?;
    Ok(outputs)
}

fn stamp(ctx: &Context, generator: &Generator) -> Stamp {
    Stamp::at(ctx.root.join(format!(
        ".xtask/generate/{}.stamp",
        generator.name.replace('/', "-")
    )))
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
        let folder = ctx.sources.as_ref()?;
        Some(SharedSources::at(folder, self.name, &recipe.hex()))
    }

    fn run(&self, ctx: &Context, log: Option<&File>) -> Result<()> {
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
            Tool::BuildRunner(package) => {
                let mut build = ctx.tool(package, "dart", &["run", "build_runner", "build"]);
                build.log_output(log)?.run()
            }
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

    /// The digest of the toolchain's version and the path and contents of every input file: those
    /// Git lists, and what the generators it builds on, all in `current`, wrote among its inputs.
    fn digest(&self, ctx: &Context, current: &[Current]) -> Result<Digest> {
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
        let mut digest = Digest::new();
        // Output differs between toolchain versions, and switching one in place keeps its path.
        let (program, args) = self.tool.version();
        digest.update(ctx.tool(".", program, args).output_text()?.as_bytes());
        for file in files {
            digest.update_file(&ctx.root, &file)?;
        }
        Ok(digest)
    }

    /// Whether `file`, root relative, is among the inputs that shape its output.
    fn reads(&self, file: &str) -> bool {
        self.inputs.iter().any(|input| lies_in(input, file))
    }

    /// The generated files below the output directories, relative to the repository root.
    fn output_files(&self, ctx: &Context) -> Result<Vec<String>> {
        let mut files: Vec<String> = listed(ctx, self.outputs, Listing::Ignored)?
            .into_iter()
            .filter(|file| is_generated(file))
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

/// Generator output by convention: Skir writes into `skirout` directories, build_runner writes
/// `.g.dart`, `.freezed.dart` and `.gr.dart` parts.
fn is_generated(relative: &str) -> bool {
    relative.split('/').any(|component| component == "skirout")
        || [".g.dart", ".freezed.dart", ".gr.dart"]
            .iter()
            .any(|suffix| relative.ends_with(suffix))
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
    use crate::test_support::{TempRoot, fake_gradlew, refusal};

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
        let digest = ONE[0].digest(&root.ctx, &[]).unwrap();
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
        record(&root.ctx, ONE[0], &ONE[0].digest(&root.ctx, &[]).unwrap()).unwrap();
        std::fs::remove_file(root.path("source/deleted.txt")).unwrap();
        assert!(!is_up_to_date_over(&root.ctx, ONE).unwrap());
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
        let generator = build_runner("panel", &[], &["panel/lib"], &["panel/lib"]);
        assert_eq!(
            generator.output_files(&root.ctx).unwrap(),
            ["panel/lib/model.g.dart", "panel/lib/skirout/types.dart"]
        );
    }
}

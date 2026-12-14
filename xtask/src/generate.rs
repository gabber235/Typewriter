//! Generated sources are build output: Git ignores them and this module writes them. Each
//! generator declares its inputs and where its output lands; it runs only when the digest of its
//! inputs changed or one of its recorded outputs is missing, so a second run is a fast no op.
//!
//! Each generator names the generators whose output it builds on, and its digest includes theirs:
//! the panel compiles against the Skir output, and the testkit and the widgetbook build on the
//! panel. A check names only the generators whose output it reads, so a backend check never
//! waits for Flutter.

use std::collections::BTreeMap;
use std::fs::File;
use std::sync::{Mutex, MutexGuard, PoisonError};
use std::time::Instant;

use anyhow::{Context as _, Result, bail};

use crate::digest::{Digest, Entry, Environment, Listing, Stamp, listed};
use crate::lock::{self, HeavyLock};
use crate::{CommandExt, Context};

pub const DESCRIBE: &str = "cargo xtask generate: bun services/protocol/generate.ts, dart run \
                            build_runner build in panel, ./gradlew \
                            :typewriter-api:writeSdkFixtures, build_runner in panel/testkit, \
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
    /// Files and directories relative to the repository root; `*` matches within one path
    /// component. Their files are those Git lists and does not ignore, as for a Cargo build.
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
            Tool::SdkFixtures => ("java", &["-version"]),
            Tool::CreationFixtures => ("dart", &["--version"]),
            Tool::FrameVectors => ("rustc", &["--version"]),
        }
    }

    /// Whether it runs Gradle in `services`, which takes turns with a stack's Gradle build
    /// ([`lock::services_gradle_turn`]).
    fn runs_gradle(&self) -> bool {
        matches!(self, Tool::SdkFixtures)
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
            // The subscription ConfigMaps are checked against each component's deployment.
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
    ),
    Generator {
        name: "sdk-fixtures",
        // The SDK compiles against the Skir types.
        needs: &["protocol"],
        inputs: &[
            "services/sdk/typewriter-api",
            "services/testing/typewriter-test-kit",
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
    // The testkit embeds the compiled SDK control fixture.
    build_runner(
        "panel/testkit",
        &["panel", "sdk-fixtures"],
        &[
            "panel/testkit/lib",
            "panel/testkit/pubspec.yaml",
            "panel/testkit/pubspec.lock",
        ],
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
        &[
            "panel/widgetbook/lib",
            "panel/widgetbook/pubspec.yaml",
            "panel/widgetbook/pubspec.lock",
        ],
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
) -> Generator {
    Generator {
        name: package,
        needs,
        inputs,
        outputs: inputs,
        files: &[],
        tool: Tool::BuildRunner(package),
    }
}

/// Every generator's name, for a caller that needs all of their output.
pub const ALL: [&str; 7] = [
    "protocol",
    "panel",
    "sdk-fixtures",
    "panel/testkit",
    "creation-fixtures",
    "panel/widgetbook",
    "frame-vectors",
];

/// Brings every generated source up to date. Program output goes to `log`, or to the terminal.
/// Takes the heavy lock before the first generator that has to run, so a run with nothing stale
/// never queues behind another build.
pub fn generate(ctx: &Context, log: Option<&File>) -> Result<()> {
    bring_up_to_date(ctx, log, &selection(&ALL)?, Lock::BeforeFirstRun)
}

/// What the panel app and its end to end drives compile against: the Skir and build_runner
/// sources of the panel and of the testkit the drives import, and what they build on. The
/// creation fixtures, the widgetbook and the frame vectors feed other suites only.
pub const PANEL_APP: [&str; 1] = ["panel/testkit"];

/// Brings only the protocol's generated sources up to date: the Skir types the services and the
/// backend compile against, all the game suite needs. Takes the heavy lock as [`generate`] does.
pub fn protocol(ctx: &Context) -> Result<()> {
    bring_up_to_date(ctx, None, &selection(&["protocol"])?, Lock::BeforeFirstRun)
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

/// Whether the generators `names` and those they build on are current, so [`step`] would run
/// nothing.
pub fn is_up_to_date(ctx: &Context, names: &[&str]) -> Result<bool> {
    is_up_to_date_over(ctx, &selection(names)?)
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

fn bring_up_to_date(
    ctx: &Context,
    log: Option<&File>,
    generators: &[&Generator],
    lock: Lock,
) -> Result<()> {
    let mut digests = Vec::new();
    let mut held = None;
    for generator in generators {
        // Held until the generator is stamped, so a thread that finds it stale meanwhile waits
        // and then finds it current.
        let _turn = turn(generator);
        let upstream = upstream(generator, &digests);
        let before = generator.digest(ctx, &upstream)?;
        if stamp(ctx, generator).is_current(&ctx.root, &before, &Environment::process()) {
            digests.push((generator.name, before));
            continue;
        }
        if matches!(lock, Lock::BeforeFirstRun) && held.is_none() {
            held = Some(HeavyLock::acquire("generate")?);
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
        generator
            .run(ctx, log)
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
        // Digested again: the protocol generator rewrites stale Skir numbers in its inputs.
        let after = generator.digest(ctx, &upstream)?;
        record(ctx, generator, &after)?;
        digests.push((generator.name, after));
    }
    Ok(())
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

/// Whether each of `generators`, digested on those it builds on, matches its stamp.
fn is_up_to_date_over(ctx: &Context, generators: &[&Generator]) -> Result<bool> {
    let mut digests = Vec::new();
    for generator in generators {
        let digest = generator.digest(ctx, &upstream(generator, &digests))?;
        if !stamp(ctx, generator).is_current(&ctx.root, &digest, &Environment::process()) {
            return Ok(false);
        }
        digests.push((generator.name, digest));
    }
    Ok(true)
}

/// The digest of what `generator` builds on: the digests of its needs, taken from `digests`, the
/// generators digested before it.
fn upstream(generator: &Generator, digests: &[(&str, Digest)]) -> Digest {
    let mut upstream = Digest::new();
    for need in generator.needs {
        let (_, digest) = digests
            .iter()
            .find(|(name, _)| name == need)
            .unwrap_or_else(|| panic!("{} runs before {need}", generator.name));
        upstream.update(digest.hex().as_bytes());
    }
    upstream
}

/// Writes `generator`'s stamp: the `digest` it ran on and the outputs it left.
fn record(ctx: &Context, generator: &Generator, digest: &Digest) -> Result<()> {
    let env = Environment::process();
    let sums = generator
        .output_files(ctx)?
        .into_iter()
        .map(|file| Entry::File(file).sum(&ctx.root, &env))
        .collect::<Result<Vec<_>>>()?;
    stamp(ctx, generator).record(digest, &sums)
}

fn stamp(ctx: &Context, generator: &Generator) -> Stamp {
    Stamp::at(ctx.root.join(format!(
        ".xtask/generate/{}.stamp",
        generator.name.replace('/', "-")
    )))
}

impl Generator {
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

    /// The digest of `upstream`, the toolchain's version and every input file's path and contents.
    fn digest(&self, ctx: &Context, upstream: &Digest) -> Result<Digest> {
        let files: Vec<String> = listed(ctx, self.inputs, Listing::Inputs)?
            .into_iter()
            .filter(|file| !is_generator_file(file))
            .collect();
        let mut digest = upstream.clone();
        // Output differs between toolchain versions, and switching one in place keeps its path.
        let (program, args) = self.tool.version();
        digest.update(ctx.tool(".", program, args).output_text()?.as_bytes());
        for file in files {
            digest.update_file(&ctx.root, &file)?;
        }
        Ok(digest)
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

/// Generator output by convention: Skir writes into `skirout` directories, build_runner writes
/// `.g.dart`, `.freezed.dart` and `.gr.dart` parts.
fn is_generated(relative: &str) -> bool {
    relative.split('/').any(|component| component == "skirout")
        || [".g.dart", ".freezed.dart", ".gr.dart"]
            .iter()
            .any(|suffix| relative.ends_with(suffix))
}

/// Whether a generator writes `relative` as one of its `files`. Such a file is output, never an
/// input: digesting it would rerun an earlier generator whose inputs contain it, such as the
/// protocol generator reading `skir-src`, after every later generator writes there.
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
    use crate::test_support::{TempRoot, fake_gradlew_written_apart, refusal, stack_context};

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
        fake_gradlew_written_apart(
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
        stack_context(&root)
            .build(&[&REALM_HOST], generation)
            .unwrap();
        assert!(is_up_to_date_over(&root.ctx, &[&SDK_FIXTURES]).unwrap());
    }

    #[test]
    fn a_generator_two_threads_bring_up_to_date_at_once_runs_once() {
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        fake_gradlew_written_apart(&root, "sleep 0.5\necho >> ../gradle-runs\n");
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
            ["protocol", "panel", "sdk-fixtures", "panel/testkit"]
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

    #[test]
    fn a_generator_is_stale_when_one_it_builds_on_changed_and_current_when_another_did() {
        const FIRST: Generator = Generator {
            name: "first",
            needs: &[],
            inputs: &["first"],
            outputs: &[],
            files: &[],
            tool: Tool::FrameVectors,
        };
        const OTHER: Generator = Generator {
            name: "other",
            needs: &[],
            inputs: &["other"],
            ..FIRST
        };
        const SECOND: Generator = Generator {
            name: "second",
            needs: &["first"],
            inputs: &["second"],
            ..FIRST
        };
        // Records each generator as if it had just run, digested the way a run digests it.
        let record_all = |ctx: &Context, generators: &[&Generator]| {
            let mut digests = Vec::new();
            for generator in generators {
                let digest = generator
                    .digest(ctx, &upstream(generator, &digests))
                    .unwrap();
                record(ctx, generator, &digest).unwrap();
                digests.push((generator.name, digest));
            }
        };
        let root = TempRoot::new();
        root.git(&["init", "--quiet"]);
        for name in ["first", "other", "second"] {
            root.write(&format!("{name}/input.txt"), name);
        }
        let all = [&FIRST, &OTHER, &SECOND];
        assert!(!is_up_to_date_over(&root.ctx, &all).unwrap());
        record_all(&root.ctx, &all);
        assert!(is_up_to_date_over(&root.ctx, &all).unwrap());

        root.write("other/input.txt", "edited");
        assert!(is_up_to_date_over(&root.ctx, &[&FIRST, &SECOND]).unwrap());

        root.write("first/input.txt", "edited");
        record_all(&root.ctx, &[&FIRST]);
        assert!(!is_up_to_date_over(&root.ctx, &[&FIRST, &SECOND]).unwrap());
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
        let digest = ONE[0].digest(&root.ctx, &Digest::new()).unwrap();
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
        let generator = build_runner("panel", &[], &["panel/lib"]);
        assert_eq!(
            generator.output_files(&root.ctx).unwrap(),
            ["panel/lib/model.g.dart", "panel/lib/skirout/types.dart"]
        );
    }
}

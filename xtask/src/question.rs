//! `cargo xtask try "<question>" -- <command>`: runs a command xtask has no command for, for one question
//! and no longer than it is worth. It takes its turn on the machine like everything else.

use std::os::unix::process::ExitStatusExt as _;
use std::path::Path;
use std::process::ExitStatus;
use std::time::{Duration, Instant};

use anyhow::{Result, bail};
use clap::Args;

use crate::Context;
use crate::digest::Digest;
use crate::lock::{self, HeavyTurn};
use crate::process::{self, Group};

#[derive(Args)]
pub struct TryArgs {
    /// What you want to know, in a sentence.
    question: String,
    /// How long the answer may take, without the wait for a turn.
    #[arg(long, default_value_t = 10)]
    minutes: u64,
    #[arg(last = true, required = true)]
    command: Vec<String>,
}

/// Runs the command with inherited stdio and returns its exit code.
pub fn run(ctx: &Context, args: &TryArgs) -> Result<u8> {
    if is_xtask(&args.command) {
        bail!("xtask commands take their own turns; run them directly");
    }
    if args.question.split_whitespace().count() < 3 {
        bail!(
            "{:?} is no question. Say what you want to know, so the answer is worth its time",
            args.question
        );
    }
    process::install_interrupt_handler();
    run_at(ctx, Path::new(lock::HEAVY_LOCK), args)
}

fn run_at(ctx: &Context, path: &Path, args: &TryArgs) -> Result<u8> {
    let mut turn = HeavyTurn::acquire_at(path, &name_of(&args.command))?;
    let started = Instant::now();
    let limit = Duration::from_secs(args.minutes * 60);
    // The marker turns a nested xtask, for example inside `sh -c`, into an error instead of a wait for
    // this turn.
    let mut group = Group::spawn(
        ctx.apart(&args.command[0])
            .args(&args.command[1..])
            .env(lock::HELD_BY_PARENT, "1"),
    )?;
    let ended = group.wait(Some(started + limit));
    let seconds = started.elapsed().as_secs();
    let code = match ended {
        Ok(status) => exit_code(status),
        Err(_) if started.elapsed() >= limit && !process::interrupted() => {
            turn.record_outcome(false);
            bail!(
                "no answer to {:?} in {} minutes. Ask something smaller, or allow more with --minutes",
                args.question,
                args.minutes
            );
        }
        Err(error) => return Err(error),
    };
    turn.record_outcome(code == 0);
    let answer = if code == 0 {
        "yes, it passed"
    } else {
        "no, it failed"
    };
    eprintln!("{} {answer} (exit {code}, {seconds} s)", args.question);
    Ok(code)
}

/// The same name for the same command, so its earlier turns say what it takes. It never shows the
/// command: its arguments can hold secrets, and the name stays in the history.
fn name_of(command: &[String]) -> String {
    let mut digest = Digest::new();
    for word in command {
        digest.update(word.as_bytes());
        digest.update(&[0]);
    }
    format!("{}{}", lock::QUESTION, &digest.hex()[..8])
}

/// The command's own code, or 128 plus the signal that ended it, as a shell reports it.
fn exit_code(status: ExitStatus) -> u8 {
    match (status.code(), status.signal()) {
        (Some(code), _) => u8::try_from(code).unwrap_or(1),
        (None, Some(signal)) => u8::try_from(128 + signal).unwrap_or(1),
        (None, None) => 1,
    }
}

/// `cargo xtask ...`, `cargo run -p xtask ...` or the xtask binary itself.
fn is_xtask(command: &[String]) -> bool {
    let program = Path::new(&command[0])
        .file_name()
        .map(|name| name.to_string_lossy());
    match program.as_deref() {
        Some("xtask") => true,
        Some("cargo") => {
            let mut args = command[1..]
                .iter()
                .map(String::as_str)
                .filter(|arg| !arg.starts_with('+'));
            match args.next() {
                Some("xtask") => true,
                Some("run") => {
                    let rest: Vec<&str> = args.collect();
                    rest.windows(2)
                        .any(|pair| matches!(pair[0], "-p" | "--package") && pair[1] == "xtask")
                        || rest
                            .iter()
                            .any(|arg| matches!(*arg, "-pxtask" | "--package=xtask"))
                }
                _ => false,
            }
        }
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use std::io::Write as _;

    use super::*;
    use crate::test_support::refusal;

    #[test]
    fn an_xtask_command_is_refused_and_others_run() {
        let xtask: [&[&str]; 5] = [
            &["cargo", "xtask", "check", "panel"],
            &["cargo", "+nightly", "xtask", "generate"],
            &["cargo", "run", "-p", "xtask", "--", "check"],
            &["cargo", "run", "--package=xtask"],
            &["xtask/target/debug/xtask", "check"],
        ];
        for command in xtask {
            assert!(
                is_xtask(
                    &command
                        .iter()
                        .map(|word| word.to_string())
                        .collect::<Vec<_>>()
                ),
                "{command:?}"
            );
        }
        let others: [&[&str]; 3] = [
            &["flutter", "test", "test/editor_test.dart"],
            &["cargo", "test", "-p", "xtask"],
            &["./gradlew", "build"],
        ];
        for command in others {
            assert!(
                !is_xtask(
                    &command
                        .iter()
                        .map(|word| word.to_string())
                        .collect::<Vec<_>>()
                ),
                "{command:?}"
            );
        }
        let message = refusal(run(&Context::new(), &asking(&["cargo", "xtask", "check"])));
        assert!(message.contains("run them directly"), "{message}");
    }

    fn asking(command: &[&str]) -> TryArgs {
        TryArgs {
            question: "Does it still work?".to_owned(),
            minutes: 1,
            command: command.iter().map(ToString::to_string).collect(),
        }
    }

    #[test]
    fn it_exits_with_the_command_code_and_stops_when_the_time_is_up() {
        let dir = tempfile::tempdir().unwrap();
        let lock = dir.path().join("heavy.lock");
        for (script, code) in [("true", 0), ("exit 3", 3), ("kill -TERM $$", 128 + 15)] {
            assert_eq!(
                run_at(&Context::new(), &lock, &asking(&["sh", "-c", script])).unwrap(),
                code,
                "{script}"
            );
        }
        let endless = TryArgs {
            minutes: 0,
            ..asking(&["sleep", "60"])
        };
        let message = refusal(run_at(&Context::new(), &lock, &endless));
        assert!(
            message.contains("no answer to \"Does it still work?\""),
            "{message}"
        );
    }

    /// A script can start Gradle, whose daemon would end with the session of whoever asked.
    #[test]
    fn any_command_runs_apart_from_the_session() {
        let dir = tempfile::tempdir().unwrap();
        let mut ctx = Context::new();
        ctx.launcher = &["env", "APART=yes"];
        let command = asking(&["sh", "-c", "test \"$APART\" = yes"]);
        assert_eq!(
            run_at(&ctx, &dir.path().join("heavy.lock"), &command).unwrap(),
            0
        );
    }

    #[test]
    fn a_run_without_a_real_question_is_refused() {
        let args = TryArgs {
            question: "test".to_owned(),
            ..asking(&["true"])
        };
        assert!(refusal(run(&Context::new(), &args)).contains("is no question"));
    }

    /// An argument can be a secret, and the history is kept for good. The holder it waits for is
    /// a worktree from before this rule, which writes its whole command into the lock's file.
    #[test]
    fn the_history_never_holds_a_command_s_arguments() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("heavy.lock");
        let mut held = std::fs::File::create(&path).unwrap();
        held.lock().unwrap();
        let holder =
            r#"{"name":"deploy --token DUMMY-HELD","worktree":"/old","pid":1,"started_at_secs":1}"#;
        held.write_all(holder.as_bytes()).unwrap();
        let waiting = std::thread::spawn({
            let path = path.clone();
            let command = [
                "sh",
                "-c",
                "true # DUMMY-SCRIPT",
                "sh",
                "--token",
                "DUMMY-OWN",
            ];
            move || run_at(&Context::new(), &path, &asking(&command)).unwrap()
        });
        let line = path.with_extension("queue");
        while !std::fs::read_dir(&line).is_ok_and(|mut line| line.next().is_some()) {
            std::thread::sleep(std::time::Duration::from_millis(10));
        }
        std::thread::sleep(std::time::Duration::from_millis(300));
        drop(held);
        assert_eq!(waiting.join().unwrap(), 0);

        let history = std::fs::read_to_string(path.with_extension("jsonl")).unwrap();

        assert_eq!(history.lines().count(), 1, "{history}");
        assert!(!history.contains("DUMMY"), "{history}");
    }

    /// Runs twice: as a normal test it runs itself under `try` through `sh -c`, the way an
    /// agent might nest `cargo xtask` inside its command; that nested copy sees the marker
    /// and checks that taking the heavy turn fails instead of waiting on its parent for ever.
    #[test]
    fn a_turn_taken_inside_another_fails_instead_of_waiting() {
        if std::env::var_os(lock::HELD_BY_PARENT).is_some() {
            // Refused before the machine's lock file is opened, so the test never touches it.
            let message = refusal(HeavyTurn::acquire("check"));
            assert!(message.contains("already has a turn"), "{message}");
            return;
        }
        let dir = tempfile::tempdir().unwrap();
        let test = std::env::current_exe().unwrap();
        let nested = [
            "sh",
            "-c",
            "\"$0\" question::tests::a_turn_taken_inside_another_fails_instead_of_waiting --exact --quiet",
            &test.display().to_string(),
        ];

        assert_eq!(
            run_at(
                &Context::new(),
                &dir.path().join("heavy.lock"),
                &asking(&nested)
            )
            .unwrap(),
            0
        );
    }
}

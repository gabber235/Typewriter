//! What a coding agent may not run or edit by itself. A build outside the harness does not wait for its turn
//! and has frozen this machine; a test run outside it proves nothing `ready` can use; and the files that
//! decide which tests run before a merge are the maintainer's and the night's.
//!
//! One change is neither refused nor let through: Claude Code editing the maintainer's rules asks the
//! maintainer, who sees the exact change. Where nobody would see it, it is refused.
//!
//! A command is refused only for the program it runs, never for a word in it, so a search for `flutter
//! test` or a commit message about it passes.

use std::io::Read as _;

use anyhow::{Context as _, Result};
use serde_json::{Value, json};

use crate::results::QUARANTINE;
use crate::short_list::file::SHORT_LIST;
use crate::short_list::rules::RULES;

pub fn check() -> Result<()> {
    let mut event = String::new();
    std::io::stdin().read_to_string(&mut event)?;
    let event: Value = serde_json::from_str(&event).context("the hook's event is no JSON")?;
    let (decision, reason) = match answer(&event) {
        Some(Answer::Ask(reason)) => ("ask", reason),
        Some(Answer::Refuse(reason)) => ("deny", reason),
        None => return Ok(()),
    };
    println!(
        "{}",
        json!({ "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": decision,
            "permissionDecisionReason": reason,
        } })
    );
    Ok(())
}

#[derive(Debug, PartialEq, Eq)]
enum Answer {
    /// The user decides, and reads this.
    Ask(String),
    /// The agent reads this.
    Refuse(String),
}

/// What stands between the tool call of `event` and running. Nothing for most.
fn answer(event: &Value) -> Option<Answer> {
    if shows_the_rules_change(event) {
        return Some(Answer::Ask(format!(
            "{RULES} decides which tests must pass before every merge: the promises that may never break, \
             and how much time the tests get. Approving makes exactly the change shown here."
        )));
    }
    refusal(event).map(Answer::Refuse)
}

/// The permission modes of Claude Code in which a question reaches the user. In the others, and in one this
/// harness does not know, something else could answer it.
const ASKING_MODES: [&str; 4] = ["default", "acceptEdits", "plan", "auto"];

/// Whether `event` changes the maintainer's rules in a way that shows the user the change and waits for a
/// yes. Only Claude Code has tools of these names. Codex must be refused: it runs a call whose hook asks.
fn shows_the_rules_change(event: &Value) -> bool {
    let is_one_of =
        |key: &str, known: &[&str]| event[key].as_str().is_some_and(|it| known.contains(&it));
    is_one_of("tool_name", &["Edit", "Write"])
        && is_one_of("permission_mode", &ASKING_MODES)
        && event["tool_input"]["file_path"]
            .as_str()
            .is_some_and(|file| guarded(file) == Some(RULES))
}

/// Why the tool call of `event` is refused, unless the user is asked about it.
fn refusal(event: &Value) -> Option<String> {
    let input = &event["tool_input"];
    let text = |key: &str| input[key].as_str();
    match event["tool_name"].as_str()? {
        "Bash" => in_command(text("command")?),
        "apply_patch" => text("command")?
            .lines()
            .filter_map(|line| line.strip_prefix("*** ")?.split_once(" File: "))
            .find_map(|(_, file)| edit(file)),
        _ => edit(text("file_path").or_else(|| text("notebook_path"))?),
    }
}

const STOP: &str = "If none of these can do it, stop and tell the user what is missing.";

/// Which of the files that decide what runs `file` is.
fn guarded(file: &str) -> Option<&'static str> {
    let file = file.trim().trim_matches(['"', '\'']);
    [RULES, SHORT_LIST, QUARANTINE]
        .into_iter()
        .find(|it| file == *it || file.ends_with(&format!("/{it}")))
}

fn edit(file: &str) -> Option<String> {
    let written = guarded(file)?;
    Some(if written == RULES {
        format!(
            "Only the maintainer changes {RULES}, and must see the exact change to approve it. In Claude \
             Code, use a normal edit (the Edit or Write tool), which asks the user, unless its permission mode \
             asks nobody. Otherwise stop and tell the user which change you want. `cargo xtask core propose` \
             lists tests to choose from."
        )
    } else {
        format!(
            "Only the night job writes {written}, and a pull request that touches it is refused. \
             `cargo xtask why <test>` says why a test is there or not. If a test should not block you, stop \
             and tell the user."
        )
    })
}

fn build(program: &str) -> String {
    format!(
        "`{program}` by itself does not wait for its turn on this shared machine, and its result counts \
         nowhere. Use `cargo xtask test <file>...` for the tests in some files, `cargo xtask ready` for the \
         whole change, or `cargo xtask try \"<question>\" -- <command>` for anything else. {STOP}"
    )
}

fn in_command(command: &str) -> Option<String> {
    simple_commands(command)
        .iter()
        .find_map(|words| of_simple(words))
}

/// Programs that run the rest of their words.
const WRAPPERS: [&str; 10] = [
    "sudo", "env", "time", "nice", "ionice", "nohup", "command", "exec", "stdbuf", "xargs",
];
const SHELLS: [&str; 4] = ["sh", "bash", "zsh", "dash"];
/// Programs that write every file they name.
const WRITERS: [&str; 5] = ["tee", "mv", "rm", "trash", "truncate"];

fn of_simple(words: &[Word]) -> Option<String> {
    if let Some(reason) = words
        .iter()
        .filter(|word| word.written)
        .find_map(|word| edit(&word.text))
    {
        return Some(reason);
    }
    let words: Vec<&str> = words
        .iter()
        .filter(|word| !word.written)
        .map(|word| word.text.as_str())
        .collect();
    let mut rest = &words[..];
    // A reserved word, a variable for one command and a wrapper with its options come before the program.
    while let Some((first, after)) = rest.split_first() {
        let reserved = matches!(
            *first,
            "if" | "then" | "else" | "elif" | "do" | "while" | "until" | "!" | "{"
        );
        let assigns = first.split_once('=').is_some_and(|(name, _)| {
            name.chars()
                .all(|it| it.is_ascii_alphanumeric() || it == '_')
        });
        if reserved || assigns {
            rest = after;
        } else if WRAPPERS.contains(&name_of(first)) {
            rest = after;
            while rest
                .first()
                .is_some_and(|it| it.starts_with('-') || it.parse::<f64>().is_ok())
            {
                rest = &rest[1..];
            }
        } else if name_of(first) == "timeout" {
            rest = after;
            while rest.first().is_some_and(|it| it.starts_with('-')) {
                rest = &rest[1..];
            }
            rest = rest.get(1..)?;
        } else {
            break;
        }
    }
    let (program, arguments) = rest.split_first()?;
    let plain: Vec<&str> = arguments
        .iter()
        .copied()
        .filter(|it| !it.starts_with(['-', '+']))
        .collect();
    let first = plain.first().copied();
    match name_of(program) {
        shell if SHELLS.contains(&shell) => {
            let at = arguments
                .iter()
                .position(|it| it.starts_with('-') && !it.starts_with("--") && it.ends_with('c'))?;
            in_command(arguments.get(at + 1)?)
        }
        "eval" => in_command(&arguments.join(" ")),
        // `devenv shell -- <command>` and `direnv exec <folder> <command>`.
        "devenv" if first == Some("shell") => {
            let at = arguments.iter().position(|it| *it == "shell")? + 1;
            let inner: Vec<&str> = arguments[at..]
                .iter()
                .copied()
                .skip_while(|it| *it == "--")
                .collect();
            in_words(&inner)
        }
        "direnv" if first == Some("exec") => in_words(arguments.get(2..)?),
        "gradlew" | "gradle" => Some(build("gradlew")),
        "flutter" if matches!(first, Some("test" | "drive")) => Some(build("flutter test")),
        "dart" if first == Some("test") => Some(build("dart test")),
        "cargo" if matches!(first, Some("test" | "t" | "nextest")) => Some(build("cargo test")),
        "sed" | "perl"
            if arguments
                .iter()
                .any(|it| it.starts_with("-i") || it.starts_with("--in-place") || *it == "-pi") =>
        {
            plain.into_iter().find_map(edit)
        }
        // What it copies or points at is only read.
        "cp" | "ln" => edit(plain.last()?),
        writer if WRITERS.contains(&writer) => plain.into_iter().find_map(edit),
        _ => None,
    }
}

fn in_words(words: &[&str]) -> Option<String> {
    let words: Vec<Word> = words
        .iter()
        .map(|text| Word {
            text: (*text).to_owned(),
            written: false,
        })
        .collect();
    of_simple(&words)
}

fn name_of(program: &str) -> &str {
    program.rsplit('/').next().unwrap_or(program)
}

#[derive(Debug, Default, PartialEq, Eq)]
struct Word {
    text: String,
    /// The file a redirection writes to.
    written: bool,
}

/// The simple commands of a shell line: what stands between `;`, `&&`, `|`, newlines, parentheses and
/// backquotes, also inside `$(...)` in double quotes. Not a whole shell, but it knows quotes, comments and
/// here documents, so the text of a commit message or a script is no command.
fn simple_commands(line: &str) -> Vec<Vec<Word>> {
    let mut found = vec![Vec::new()];
    let mut word: Option<Word> = None;
    let mut writes = false;
    let mut here: Vec<String> = Vec::new();
    let mut names_here = false;
    let mut quoted = false;
    let mut chars = line.chars().peekable();
    // Ends the word, and with `$last` the command too.
    macro_rules! end {
        ($last:expr) => {
            if let Some(ended) = word.take() {
                if std::mem::take(&mut names_here) {
                    here.push(ended.text);
                } else {
                    found.last_mut().expect("never empty").push(ended);
                }
            }
            if $last {
                found.push(Vec::new());
            }
        };
    }
    while let Some(next) = chars.next() {
        match next {
            '"' => {
                quoted = !quoted;
                word.get_or_insert_with(Word::default).written |= std::mem::take(&mut writes);
            }
            '\\' => match chars.next() {
                // The line goes on.
                Some('\n') | None => {}
                Some(it) => {
                    let word = word.get_or_insert_with(Word::default);
                    word.written |= std::mem::take(&mut writes);
                    word.text.push(it);
                }
            },
            '$' | '`' if next == '`' || chars.peek() == Some(&'(') => {
                let mut inner = String::new();
                if next == '`' {
                    inner.extend(chars.by_ref().take_while(|it| *it != '`'));
                } else {
                    chars.next();
                    let mut depth = 1;
                    for it in chars.by_ref() {
                        match it {
                            '(' => depth += 1,
                            ')' => depth -= 1,
                            _ => {}
                        }
                        if depth == 0 {
                            break;
                        }
                        inner.push(it);
                    }
                }
                let at = found.len() - 1;
                found.splice(at..at, simple_commands(&inner));
                word.get_or_insert_with(Word::default);
            }
            _ if quoted => word.get_or_insert_with(Word::default).text.push(next),
            '\'' => {
                let word = word.get_or_insert_with(Word::default);
                word.written |= std::mem::take(&mut writes);
                word.text
                    .extend(chars.by_ref().take_while(|it| *it != '\''));
            }
            '#' if word.is_none() => {
                while chars.peek().is_some_and(|it| *it != '\n') {
                    chars.next();
                }
            }
            '\n' => {
                end!(true);
                for name in here.drain(..) {
                    loop {
                        let text: String = chars.by_ref().take_while(|it| *it != '\n').collect();
                        if text.trim_start_matches('\t') == name || chars.peek().is_none() {
                            break;
                        }
                    }
                }
            }
            ';' | '|' | '(' | ')' => {
                end!(true);
            }
            '&' => {
                // `&>` and `2>&1` redirect; anything else ends the command.
                if chars.peek() != Some(&'>') && !writes {
                    end!(true);
                } else {
                    writes = false;
                }
            }
            '<' => {
                end!(false);
                if chars.peek() == Some(&'<') {
                    chars.next();
                    match chars.peek() {
                        // A here string is a word.
                        Some('<') => {
                            chars.next();
                        }
                        Some('-') => {
                            chars.next();
                            names_here = true;
                        }
                        _ => names_here = true,
                    }
                }
            }
            '>' => {
                // The number of a stream is no word.
                if word
                    .as_ref()
                    .is_some_and(|it| it.text.chars().all(|it| it.is_ascii_digit()))
                {
                    word = None;
                }
                end!(false);
                writes = true;
            }
            it if it.is_whitespace() => {
                end!(false);
            }
            it => {
                let word = word.get_or_insert_with(Word::default);
                word.written |= std::mem::take(&mut writes);
                word.text.push(it);
            }
        }
    }
    end!(false);
    found.retain(|words| !words.is_empty());
    found
}

#[cfg(test)]
mod tests {
    use super::*;

    /// An event of Claude Code changing `file`.
    fn edits(tool: &str, file: &str, mode: Option<&str>) -> Value {
        let mut event = json!({ "tool_name": tool, "tool_input": { "file_path": file } });
        if let Some(mode) = mode {
            event["permission_mode"] = mode.into();
        }
        event
    }

    fn bash(command: &str) -> Option<String> {
        refusal(&json!({ "tool_name": "Bash", "tool_input": { "command": command } }))
    }

    #[test]
    fn a_build_or_test_tool_by_itself_is_refused_and_names_the_way() {
        for command in [
            "./gradlew test",
            "cd services && ./gradlew :realm:test --tests X",
            "services/gradlew -p services check",
            "source env.sh; flutter test test/a_test.dart 2>&1 | tail -5",
            "RUST_LOG=debug cargo test --workspace",
            "cargo +nightly test",
            "timeout 60 cargo nextest run",
            "(cd panel && dart test)",
            "time nice -n 19 flutter test",
            "bash -lc 'cd panel && flutter test'",
            "devenv shell -- flutter test",
            "echo \"$(./gradlew properties)\"",
            "if ./gradlew check; then echo ok; fi",
            "cat <<EOF > /tmp/a\nhello\nEOF\n./gradlew test",
        ] {
            let reason = bash(command).unwrap_or_else(|| panic!("{command} passes"));
            assert!(reason.contains("cargo xtask test <file>"), "{reason}");
            assert!(reason.contains("stop and tell the user"), "{reason}");
        }
    }

    #[test]
    fn what_only_mentions_them_or_goes_through_the_harness_passes() {
        for command in [
            "cargo xtask ready",
            "cargo xtask test panel/test/a_test.dart",
            "cargo xtask try \"Does it start?\" -- ./gradlew :realm:run",
            "rg 'flutter test' panel",
            "cat services/gradlew",
            "git commit -m \"build: call ./gradlew once; flutter test twice\"",
            "git commit -F - <<'EOF'\ntest: it\n\nflutter test and ./gradlew test pass\nEOF",
            "# ./gradlew test\nls",
            "cargo build",
            "flutter pub get",
            "dart format .",
            "cat harness/short-list.toml > /tmp/list",
            "git diff harness/quarantine.toml",
            "cp harness/test-rules.toml.bak /tmp/a",
            "cp harness/test-rules.toml /tmp/a",
        ] {
            assert_eq!(bash(command), None, "{command}");
        }
    }

    #[test]
    fn the_files_that_decide_what_runs_are_not_an_agent_s_to_write() {
        for command in [
            "echo > harness/short-list.toml",
            "sed -i 's/240/900/' harness/test-rules.toml",
            "cat a | tee -a harness/quarantine.toml",
            "mv /tmp/a \"/repo/harness/quarantine.toml\"",
            "cp -f /tmp/a harness/quarantine.toml",
        ] {
            assert!(bash(command).is_some(), "{command}");
        }
        for list in [SHORT_LIST, QUARANTINE] {
            let event = edits("Edit", &format!("/repo/{list}"), Some("default"));
            let Some(Answer::Refuse(reason)) = answer(&event) else {
                panic!("{list} is not refused");
            };
            assert!(reason.contains("cargo xtask why"), "{reason}");
        }
        let other = edits("Edit", "/repo/harness/infrastructure.toml", Some("default"));
        assert_eq!(answer(&other), None);
    }

    #[test]
    fn an_edit_of_the_rules_asks_the_user_where_the_user_sees_it() {
        for tool in ["Edit", "Write"] {
            for mode in ["default", "acceptEdits", "plan", "auto"] {
                let event = edits(tool, "/repo/harness/test-rules.toml", Some(mode));
                let Some(Answer::Ask(reason)) = answer(&event) else {
                    panic!("{tool} in {mode} does not ask");
                };
                assert!(reason.contains("must pass before every merge"), "{reason}");
                assert!(
                    reason.contains("Approving makes exactly the change"),
                    "{reason}"
                );
            }
        }
    }

    #[test]
    fn a_change_of_the_rules_nobody_would_see_is_refused() {
        let rules = "/repo/harness/test-rules.toml";
        let patch =
            |file: &str| format!("*** Begin Patch\n*** Update File: {file}\n@@\n*** End Patch");
        let mut events: Vec<Value> = [
            None,
            Some("bypassPermissions"),
            Some("dontAsk"),
            Some("new"),
        ]
        .into_iter()
        .flat_map(|mode| ["Edit", "Write"].map(|tool| edits(tool, rules, mode)))
        .collect();
        for (tool, command) in [
            ("Bash", format!("sed -i 's/240/900/' {rules}")),
            ("Bash", format!("cat <<'EOF' > {rules}\n[limits]\nEOF")),
            ("apply_patch", patch("harness/test-rules.toml")),
        ] {
            events.push(json!({
                "tool_name": tool, "permission_mode": "default", "tool_input": { "command": command },
            }));
        }
        for event in events {
            let Some(Answer::Refuse(reason)) = answer(&event) else {
                panic!("{event} is not refused");
            };
            assert!(reason.contains("use a normal edit"), "{reason}");
            assert!(reason.contains("tell the user"), "{reason}");
        }
    }

    #[test]
    fn a_patch_of_the_other_files_is_refused() {
        let patch = "*** Begin Patch\n*** Update File: harness/quarantine.toml\n@@\n*** End Patch";
        assert!(
            refusal(&json!({ "tool_name": "apply_patch", "tool_input": { "command": patch } }))
                .is_some()
        );
    }
}

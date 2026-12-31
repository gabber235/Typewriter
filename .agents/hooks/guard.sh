#!/bin/sh
# Claude Code (.claude/settings.json) and Codex (.codex/hooks.json) call this before an agent runs a command
# or edits a file. The rules are `cargo xtask hook agent` (xtask/src/hooks/agent.rs). Without a harness that
# knows them, as in a new worktree, a coarse look at the text does.
event=$(cat)
xtask=$(dirname "$0")/../../xtask/target/debug/xtask
if [ -x "$xtask" ] && answer=$(printf '%s' "$event" | "$xtask" hook agent 2>/dev/null); then
  printf '%s' "$answer"
  exit 0
fi
case $event in
  *"cargo xtask"*) ;;
  *gradlew* | *"flutter test"* | *"dart test"* | *"cargo test"* | *harness/short-list.toml* | *harness/quarantine.toml* | *harness/test-rules.toml*)
    printf '%s' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"This may go around the harness. Run `cargo xtask doctor` once, which builds the harness of this worktree, and try again: then only what really does is refused. Tests run through `cargo xtask ready`, `cargo xtask test <file>` or `cargo xtask try \"<question>\" -- <command>`."}}'
    ;;
esac

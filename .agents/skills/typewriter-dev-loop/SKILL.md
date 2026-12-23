---
name: typewriter-dev-loop
description: Runs Typewriter's stacks and end to end suites and finds out why a run failed. Use to run or repeat a suite, reproduce a CI failure, find logs, traces and screenshots, or start the panel or Paper in the main checkout.
---

# Typewriter dev loop

`cargo xtask stack run` and `cargo xtask e2e` start and stop everything themselves. Their `--help` lists the
stacks and suites.

- Read the results of a failed run before you run it again.
- To run the panel suite exactly as CI splits it, use `cargo xtask e2e panel-web --as-ci`. It runs every
  shard, each on a fresh stack. To reproduce one CI job, such as `panel-web-2-of-2`, use `--shard 2/2`.
- To look for a scenario that depends on another, add `--shuffle`. It prints the seed, and
  `--shuffle=<seed>` repeats that order, also with `--shard`, `--as-ci` or `--only`.
- Never start game tests through Gradle. They need the stack's environment.
- Never run the `full` suite in an agent worktree. It deploys to a cluster.

## Where to look

A shard's `<suite>` is its CI job's name, such as `panel-web-2-of-2`.

| Look for | In |
|---|---|
| Outcome of each case | `.xtask/results/<suite>/test_run.json` |
| Screenshots, logs and spans of a failed panel case | `.xtask/results/<suite>/attempts/<n>/.../failures/<case>/` |
| Logs of Paper, the pool and the clients | `.xtask/results/<suite>/logs/<n>/` |
| Traces of a suite | `.xtask/state/e2e/<suite>/traces.jsonl` |
| How long each heavy build queued and ran and how much memory it took, with the Gradle cache hits of a check | `~/.local/state/typewriter/heavy.jsonl`, one line per turn, all worktrees |
| Logs and traces of `stack run` | `.xtask/state/stack/logs/` and `telemetry/traces.jsonl` |

A successful reply only means the request was accepted. Follow the trace to the work that came after it.

## Main checkout only

- **Backend:** `cargo xtask deploy local`.
- **Paper:** the IntelliJ configurations in `.run/`, never the command line. Run only one Realm.
- **Services without a Paper restart:** `cargo xtask heavy -- ./gradlew :engine-paper:stagePaperArtifacts`
  in `services/`.
- **Panel:** `cargo xtask heavy -- flutter run -d chrome --web-port=2350
  --dart-define-from-file=config/local.json` in `panel/`. Signing in only works on port 2350.

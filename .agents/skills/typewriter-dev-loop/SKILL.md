---
name: typewriter-dev-loop
description: Runs Typewriter on this machine and finds out why a run failed. Use to start the panel, backend or game stack, run or repeat an end to end suite, reproduce a CI failure, or find logs, traces and screenshots.
---

# Typewriter dev loop

xtask starts, stops and cleans up everything here. For a broken toolchain run `cargo xtask doctor`. To see
the commands behind a check, use `cargo xtask check <area> --print`.

## Run something against a stack

`cargo xtask stack run -- <command>` starts this worktree's stack, runs the command and stops the stack.

- The default stack has the panel's backend, an organization and a Realm host. `--spec backend` starts
  only the backend, `--spec game` adds the engine.
- The command gets `STACK_*` variables. `.xtask/state/stack/` holds `panel.json` and `realm.properties`.
- Run `cargo xtask generate` first when the command needs generated sources beyond the protocol.
- After an interrupted run, `cargo xtask doctor` shows stacks left behind and `cargo xtask stack gc` ends
  them. Other worktrees run stacks too, so check whose they are first.

## Run an end to end suite

`cargo xtask e2e <suite>`:

- `panel` and `panel-web`: the panel as a desktop app, and in Chrome.
- `game`: the product with real Minecraft clients. `--clients 1` fits a busy machine, when the
  requirements allow it.
- `playtest`: the game test framework itself, without a stack.
- `full`: CI only, because it deploys to a cluster. Never run it in an agent worktree.

Use `--only CONN-1` for single requirements and `--repeat <n>` for a flaky one. To reproduce a CI job, give
it the same `--shard 2/2`, so the scenarios run in the same order. Start game tests through xtask, never
through Gradle, which lacks the stack's environment.

## Find out why it failed

Read the results before running again. CI uploads only step logs and public evidence, so reproduce the
failure here when you need more.

| Look for | In |
|---|---|
| Outcome of each case | `.xtask/results/<suite>/test_run.json` |
| Screenshots, logs and spans of a failed panel case | `.xtask/results/<suite>/attempts/<n>/.../failures/<case>/` |
| Logs of Paper, the pool and the clients | `.xtask/results/<suite>/logs/<n>/` |
| Traces of a suite | `traces.jsonl` in `.xtask/state/e2e/<suite>/` |
| Service logs and traces of `stack run` | `logs/` and `telemetry/traces.jsonl` in `.xtask/state/stack/` |

- A successful reply only means the request was accepted. Follow the trace to the work that came after it.
- A missing signal is not a missing event. Check that the newest record falls inside the run.
- When `GameUnavailable` names a `pool.log`, a stuck pool holds `pool.lock`. Read that log.

## Main checkout only

Never do these in an agent worktree.

- **Backend:** `cargo xtask deploy local` builds, pushes and restarts it on `k3d-seamlezz-local`.
- **Paper:** start it with the IntelliJ configurations `Paper Embedded` or `Paper Kubernetes`, never from
  the command line. Run only one Realm.
- **Services without a Paper restart:** from `services/`,
  `cargo xtask heavy -- ./gradlew :engine-paper:stagePaperArtifacts`.
- **Panel:** from `panel/`, `cargo xtask heavy -- flutter run -d chrome --web-port=2350
  --dart-define-from-file=config/local.json`. Signing in only works on port 2350.

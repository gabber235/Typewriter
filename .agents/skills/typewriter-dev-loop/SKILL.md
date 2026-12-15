---
name: typewriter-dev-loop
description: Run Typewriter locally: builds, the agent stack, Paper, the panel, service artifacts, deploy, and what to do when the harness misbehaves.
---

# Typewriter Dev Loop

## Builds
- One heavy build at a time (Gradle, Cargo, `build_runner`, `flutter run`); `cargo xtask` steps
  queue on a machine wide lock. A heavy command without an xtask step (`flutter test`,
  `./gradlew`, `cargo test`) joins that queue as `cargo xtask heavy -- <command>`.
- `cargo xtask check --print` shows the plain command behind every step; run `cargo xtask doctor`
  first when the harness itself misbehaves.

## Agent stack
- `cargo xtask stack run -- <command>` starts this worktree's stack, runs the command and stops
  it. `--spec panel` (default) adds the provisioned organization and a bound Realm host;
  `--spec backend` stops at the backend components.
- When the command needs the panel's or another non protocol generated source, run
  `cargo xtask generate` first: `stack run` brings only the protocol up to date.
- Addresses: `.xtask/state/stack/panel.json`, `realm.properties`, the command's `STACK_*`
  environment. Logs: `.xtask/state/stack/logs/`.
- A killed run can leave processes: `cargo xtask stack gc` (doctor reports them).

## End to end failures
- `cargo xtask e2e <suite> --only CONN-1` reruns one scenario; `--repeat <n>` hunts a flaky one.
- CI splits the panel web suite over runners (`e2e (panel-web-2-of-2)`, its logs in
  `logs-e2e-panel-web-2-of-2`); `--shard 2/2` runs exactly the scenarios that job ran, in its order,
  when a failure depends on what ran before it. Locally a suite runs whole.
- The shards split by `panel/integration_test/scenario_times.toml`; when their CI times drift apart,
  a whole local run with `cargo xtask e2e panel-web --record-times` rewrites it from what that run
  measured.
- A run's results folder is `.xtask/results/<target prefix><device>/`: `panel`, `panel-web`, or
  `full-panel-web` on the CI cluster.
- A failed attempt leaves `attempts/<n>/[<drive>/]failures/<case>/` there (a drive other than the
  scenario drive has its own folder): the failure screenshot, `panel.log` (the panel's debugPrint
  and its error), `drive.log` and every service log cut to the attempt's time window, and
  `spans.otlp.jsonl` (the panel, backend and Realm spans of the traces the scenario started). It
  stays local, since a failed CI job uploads only its step logs and what `cargo xtask evidence
  stage` writes to `.xtask/public`; read it before rerunning.

## Game suite
- `cargo xtask e2e game` runs the product's `src/gameTest` requirements against real Minecraft
  clients on a Paper in normal time, one attempt at a time, inside the stack's `game` spec (evidence in `.xtask/state/e2e/game`).
  `cargo xtask e2e playtest` runs the framework's own (`services/playtest`) the same way, without a
  stack. It builds
  first, then boots its own pool, Paper and clients; never start them by hand. The pool lives exactly as long as the Gradle build. When a stuck pool still holds
  `pool.lock`, the next run fails with `GameUnavailable` naming `pool.log`; read that log.
- `--only GROUP-1,CHAT-1` runs those requirements; `--repeat <n>` runs exactly n attempts of each,
  to hunt a flaky one.
- A smaller pool: `cargo xtask e2e game --clients 1` (default 3 clients). A `game` Paper loads
  Typewriter, which needs the stack's environment, so a direct `./gradlew gameTest` of the product
  fails as its Paper boots, naming the missing variable; the build itself needs no stack.
- Results: `.xtask/results/game/` holds `test_run.json` and `logs/<n>/` with `pool.log`, `paper.log` and `client-gv-<i>.log` for
  the newest 3 runs. Read them before rerunning.

## Main checkout only
- Backend deploy: `cargo xtask deploy local`; builds, pushes, restarts on `k3d-seamlezz-local`.
- Paper starts from the IntelliJ run configurations in `.run/` (`Paper Embedded`,
  `Paper Kubernetes`), never from the command line.
- Service artifacts without a Paper restart:
  `cargo xtask heavy -- ./gradlew :engine-paper:stagePaperArtifacts` from `services/`; the loader
  imports from `plugins/Typewriter/artifacts/inbox/manual`.
- Run only one Realm locally.
- Panel: from `panel/`, `flutter run -d chrome --web-port=2350
  --dart-define-from-file=config/local.json`, then `http://localhost:2350` (port required by the
  auth redirect URIs).

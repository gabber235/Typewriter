---
name: typewriter-dev-loop
description: Build and run Typewriter locally, diagnose harness failures, reproduce CI scenarios and inspect game or panel evidence.
---

# Typewriter dev loop

Use the root build and worktree rules. Run `cargo xtask doctor` for toolchain problems
and `cargo xtask check --print` to inspect the commands behind the checks.

## Worktree stack

- `cargo xtask stack run -- <command>` owns startup and shutdown. The default panel
  spec provisions an organization and bound Realm host. Use `--spec backend` for just
  the backend or `--spec game` to add the engine binder to the panel stack.
- Run `cargo xtask generate` first if the command needs generated sources beyond the
  protocol. Look in `.xtask/state/stack/` for `panel.json`, `realm.properties` and
  `logs/`. The child command also receives `STACK_*` variables.
- After an interrupted run, check doctor for abandoned stacks. `cargo xtask stack gc`
  kills orphaned processes and releases ports. Follow the root destructive action rule.

## End-to-end suites

Use `cargo xtask e2e <suite>` with `panel`, `panel-web`, `game` or `playtest`.
The CI-only `full` suite deploys to a cluster and is forbidden in agent worktrees.
Use `--only CONN-1` or comma-separated requirement IDs and `--repeat <n>` to
investigate flakes. Inspect `.xtask/results/<suite>/` before rerunning.

- For panel CI failures, reproduce the job's shard with e.g. `--shard 2/2` to preserve
  scenario order. A whole `panel-web --record-times` run rewrites
  `panel/integration_test/scenario_times.toml` when shards need rebalancing.
- Panel attempts keep screenshots, panel, driver and service logs and trace spans under
  `attempts/<n>/[<drive>/]failures/<case>/`. CI uploads step logs and staged public
  evidence only.
- Traces are in `traces.jsonl` in `.xtask/state/stack/telemetry/` for `stack run` and in
  `.xtask/state/e2e/<suite>/` for the suites. Failed panel cases keep `spans.otlp.jsonl`.
- `game` runs product requirements against real clients on Paper inside the game stack.
  `playtest` exercises the framework in `services/playtest` without a stack. Let xtask
  manage the pool, Paper and clients. Direct product Gradle runs lack the stack environment.
  Use `--clients 1` for a smaller pool when the requirements permit it (default 3).
- Read `test_run.json` and `logs/<n>/` for pool, Paper and client logs. If a stuck pool
  holds `pool.lock`, read the `pool.log` named by `GameUnavailable`.

## Main checkout only
- Backend deploy: `cargo xtask deploy local`; builds, pushes, restarts on `k3d-seamlezz-local`.
- Paper starts from the IntelliJ run configurations in `.run/` (`Paper Embedded`,
  `Paper Kubernetes`), never from the command line.
- Service artifacts without a Paper restart:
  `cargo xtask heavy -- ./gradlew :engine-paper:stagePaperArtifacts` from `services/`; the loader
  imports from `plugins/Typewriter/artifacts/inbox/manual`.
- Run only one Realm locally.
- Panel: from `panel/`, `cargo xtask heavy -- flutter run -d chrome --web-port=2350
  --dart-define-from-file=config/local.json`, then `http://localhost:2350` (port required by the
  auth redirect URIs).

# Typewriter

Minecraft Paper plugin for interactive quests, NPC dialogues and cinematics: Kotlin services,
a Rust and wasmCloud backend, a Flutter panel, and Skir contracts shared between them.

## Rules

- Pre-release: change the design and every consumer together. No migrations, compatibility
  shims, deprecated paths, or contract version bumps, and do not ask whether to add one.
- Work in `services/`, `backend/`, `panel/` and `skir-src/`. `engine/`, `extensions/`,
  `module-plugin/` and `app/` are legacy references; never modify them.
- When a design record is created or updated, keep it in `docs/design/`; commit design records
  only when asked or when a design topic is finished. Worktrees read the matching record before
  building.
- Ask before destructive operations, ugly hacks, or build system changes.
- devenv provides every tool; `cargo xtask` is the only command surface (`cargo xtask --help`).
  A heavy command xtask has no command for (`flutter test`, `./gradlew`, `cargo test`) runs
  through `cargo xtask heavy -- <command>`, which queues behind other heavy builds.
- When a heavy command reports that it is waiting for the lock, let it wait: run it in the
  background and wait for its exit. Never stop the holder or build your own lock.
- Generated sources are build output and never committed; `cargo xtask generate` rebuilds them,
  and `.ignore` keeps them visible to `rg` and `fd`.
- Agent worktrees never deploy, never touch k3d or `kubectl`, and never start Paper or another
  server by hand; leave servers stopped.

## Scope

- Design the model for the long run: few general primitives, never a weaker model or a one off
  mechanism. Build it in slices: each pull request delivers one slice a player or creator can use,
  about 2k lines of product code. A slice may leave parts of the model unbuilt but never blocks
  them; later slices fit without reshaping it. A smaller model is never the answer to a large
  change; a smaller slice of the full model is.

## Tests

- Prove each behaviour at the lowest layer that can, without mocks: a unit test when one proves
  it, an integration test only when a unit test would need a pile of mocks, end to end only when
  integration cannot see it. That one layer proves it; the others do not repeat it. The
  `typewriter-testing` skill names the layers and their harnesses.
- Move, don't remove: to cut test or CI cost, move a guarantee to another layer or tier. Delete
  only overhead that guarantees nothing.
- Build every layer test first: write the failing test, see it fail for the expected reason, then
  write the code.

## Done

- Run `cargo xtask check <area>` for every area touched and always `cargo xtask check quality`;
  `cargo xtask check --list` names the areas a change affects.
- Before reporting planned work done, run one code health review (the `code-health-review` skill)
  with the checklist below.

## Review

One review per pull request, one round.

- An item blocks only with shown harm: a bug, a broken guarantee, an old path left live, a test
  that proves nothing. Everything else goes on the pull request's Later list or an issue, so the
  pull request does not widen.
- A second round only checks that the first round's blocking items are fixed, and raises nothing
  new. A third needs the maintainer.
- A bigger idea goes on the Later list, unless it shows the change rests on a wrong model.
- Besides the general lenses, check what Typewriter changes most often get wrong:
  - An old concept left alive: every concept the change replaces is deleted, migrated, or kept
    with a stated reason. `cargo xtask review leftovers <term>...` lists every file still naming
    it, and `cargo xtask review callers <file> <symbol>` every caller left at head.
  - A new system beside the old one, with the old entry points (workflows, scripts, documentation
    pipelines) still live: `cargo xtask review siblings <path>`.
  - A new surface that only forwards to the old model: `cargo xtask review forwards` and
    `similar`.
  - Code the change worked around instead of fixing: `cargo xtask review neighbours` and
    `history`. `cargo xtask review --help` lists the other tools.
  - An area the new system does not cover yet (documentation, release, bots, other workflows)
    that the plan does not name as a non goal.
  - A slice that blocks a later part of the model.
  - Tests, judged with the `typewriter-testing` skill.

## Git

- Branches are `<type>/<topic>` with a conventional commit type (`feat/`, `fix/`, `chore/`,
  `refactor/`, `docs/`, ...). Sibling repositories (`AGENTS.local.md`) push to the branch their pin
  follows (Infrastructure: `v3`) and are referenced by pinned git revision, never by local path.
- Keep a pull request in draft while iterating: each push runs the checks of the areas it touches.
  Marking it ready for review also runs the game suites and the panel web end to end suite, so
  mark it ready once the review is done. Pull requests merge by squash; the title is the
  conventional commit.

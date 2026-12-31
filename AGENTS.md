# Typewriter

**Never edit `legacy/`.** It is the 0.9 code, kept as a reference for converting features.

## Building

- Nothing is released yet. Change a design and everything that uses it together, without migrations,
  compatibility code or version bumps. Do not ask whether to add them.
- Read the matching record in `docs/design/` first. Commit design records only when asked or when the
  topic is finished.
- Ask before changing the build system.
- In an agent worktree, never deploy, use k3d or kubectl, or start Paper or another server by hand.

## Checking

- `cargo xtask test <file>...` runs the tests you work on, with `--name <text>` for one case.
- `cargo xtask e2e game --only <id>` runs a game test, and `cargo xtask e2e oldest-paper` the oldest Paper we
  support. Run them directly, not inside `try`.
- `cargo xtask ready` answers whether the change can be handed in, and names the first thing to fix. It
  fixes the style, merges the newest base, compiles, and runs your new and edited tests, what failed here
  before, the core tests and what of the short list ran the code you changed. It says how many and why.
  Only `READY` counts. It covers the files as they are at that moment.
- `cargo xtask try "<question>" -- <command>` runs anything else, to answer one question.
- These are the only ways to run tests or a build. They wait for their turn on this shared machine, so
  start them in the background, one at a time. Never stop another run, and never write a script that
  queues, retries or judges them.
- Do not commit or edit while `ready` runs. Editing while it waits is fine.
- GitHub checks only the title and the quick part of a pull request, in minutes, so `ready` is what tests
  it before the merge. After a merge GitHub runs every part with the whole short list and the key journeys
  on the newest `features/v1`, and reports a failure on Discord. Fix that before merging anything else.
- The night runs everything in full and finds the merge that broke a test.
  `cargo xtask test --night <date>/<n>` repeats what it found.
- The night writes `harness/short-list.toml`. Only the maintainer changes `harness/test-rules.toml` and
  `harness/quarantine.toml`.

## Harness problems

- When xtask lacks something, or fails on itself instead of the change, stop and tell the user what is
  missing. Do not work around it.
- Fix the harness in a pull request of its own to `features/v1`. A branch that needs the fix merges it.

## Tests

- Write the failing test first, for features too.
- Prove each behaviour once, at the lowest layer that needs no mocks.
- To make tests cheaper, move a guarantee to a lower layer or to the night. Never delete it.

## Review

- Run one `code-health-review` per PR. Only shown harm blocks. Everything else goes on the PR's Later list.
- A second round checks only the first round's blockers. A third needs the maintainer.
- After replacing a concept, run `cargo xtask review leftovers <old names>` and account for every hit.

## Git

- Name branches `<type>/<topic>`. The PR title becomes the squash commit.
- Keep a PR in draft until `ready` passes. Merge it once `gate` is green.
- Pin sibling repositories by Git revision, never by local path. Infrastructure's pin follows `main`.

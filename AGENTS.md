# Typewriter

Typewriter is a Minecraft Paper plugin for quests, NPC dialogue and cinematics. Product code lives in
`services/` (Kotlin), `backend/` (Rust on wasmCloud), `panel/` (Flutter) and `skir-src/` (the contracts
they share). `legacy/` is the 0.9 code, kept only as a reference for converting features. **Never edit
it.**

## Commands

Run everything through `cargo xtask`, inside the devenv shell or prefixed with `devenv shell --`.

- `cargo xtask check --list --base <base-ref>` lists the areas your change affects. Use `HEAD` as the
  base for uncommitted work alone.
- `cargo xtask check quality <area>...` checks them. Always include `quality`, even for Markdown.
- `cargo xtask generate` rebuilds generated sources. Change the generator or its input, never the
  output, and never commit the output.
- `cargo xtask heavy -- <command>` runs a heavy command xtask lacks, such as `flutter test`,
  `./gradlew` or `cargo test`. One machine wide lock is shared by all worktrees. When it is taken, wait
  in the background. Never stop the holder or make another lock.

## Building

- Read the matching record in `docs/design/` first. Commit design records only when asked or when the
  topic is finished.
- Nothing is released yet. Change a design and everything that uses it together, without migrations,
  compatibility code, deprecated paths or version bumps, and without asking whether to add them.
- Build a few general primitives. Deliver one usable slice per PR, about 2,000 lines of product code. A
  smaller slice is fine, a model that blocks the later slices is not.
- Ask before destructive operations, ugly hacks and build system changes.
- In an agent worktree, never deploy, use k3d or kubectl, or start Paper or another server by hand. The
  `typewriter-dev-loop` skill shows how xtask runs them for you.

## Tests

- Write the failing test first and see it fail for the expected reason.
- Prove each behaviour once, at the lowest layer that needs no mocks: unit, then integration, then end to
  end. The `typewriter-testing` skill lists the harnesses.
- To make tests or CI cheaper, move a guarantee to another layer or tier. Delete only what guarantees
  nothing.

## Review

- Run one `code-health-review` per PR before calling planned work complete. Only shown harm blocks: a
  bug, a broken guarantee, an obsolete path still in use, a test that proves nothing. Everything else
  goes on the PR's Later list.
- A second round checks only the first round's blockers. A third needs the maintainer.
- Check that later slices still fit, and that the plan names areas it leaves out, such as documentation
  and release workflows.
- After replacing a concept, account for every old path that remains. `cargo xtask review --help` lists
  the tools that find them.

## Git

- Name branches `<type>/<topic>` and give PRs a conventional commit title. It becomes the squash commit.
- Keep a PR in draft while you iterate. Every push runs the affected checks, and marking it ready adds
  the end to end suites.
- Pin sibling repositories by Git revision, never by local path. Push a sibling's change to the branch
  its pin follows (`v3` for Infrastructure).

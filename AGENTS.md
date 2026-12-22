# Typewriter

Typewriter is a Minecraft Paper plugin for quests, NPC dialogue and cinematics.
Product code lives in `services/` (Kotlin), `backend/` (Rust and wasmCloud), `panel/`
(Flutter) and `skir-src/` (shared contracts). `legacy/` is the 0.9 code, kept only as a
reference for converting features. **Never edit** it.

## Scope

- Read the matching record in `docs/design/` before building. Keep design records there
  and commit them only when asked or when the topic is finished.
- Pre-release, change the design and all consumers together. No migrations, compatibility
  shims, deprecated paths or contract version bumps. Do not ask whether to add them.
- Use a few general primitives. Deliver one usable slice per PR (about 2k lines of product
  code). Reduce the slice if needed while keeping the model ready for later slices.
- Ask before destructive operations, ugly hacks or build system changes.

## Worktrees and builds

- Agent worktrees never deploy, touch k3d or kubectl, or start Paper or other servers by
  hand. Leave servers stopped. See `typewriter-dev-loop` for harness-managed runs.
- Use `cargo xtask --help` in devenv. Outside the shell, use `devenv shell -- cargo xtask …`.
  For a heavy command xtask lacks, use `cargo xtask heavy -- <command>` (e.g. `flutter test`,
  `./gradlew`, `cargo test`). If queued, let it run in the background and wait for its exit.
  Never stop the lock holder or create another lock.
- Edit generators or inputs and rebuild with `cargo xtask generate`. Never commit generated
  sources. `.ignore` keeps them visible to rg and fd.

## Tests

- Prove each behaviour once at the lowest sufficient layer without mocks. Use a unit test
  when it suffices, integration when a unit test would need mocks, and end to end only
  when integration cannot observe the outcome. See `typewriter-testing` for harnesses.
- At every layer write the failing test first, see it fail for the expected reason, then
  write the code.
- To reduce test or CI cost, move guarantees between layers or tiers. Delete only overhead
  that guarantees nothing.

## Verification and review

- List affected CI areas with `cargo xtask check --list --base <base-ref>` (use HEAD for
  uncommitted changes alone). Run `cargo xtask check <area>...` for all affected areas
  and always run `cargo xtask check quality`, even for Markdown.
- Before reporting planned work complete, run one `code-health-review` per PR. Block only
  on demonstrated harm such as bugs, broken guarantees, obsolete paths still in use or
  ineffective tests. Put other ideas on the PR's Later list or in an issue.
- A second round verifies only the original blockers. A third needs the maintainer.
- Check tests with `typewriter-testing`. Check that later slices still fit and that the plan
  names uncovered areas such as documentation, release workflows and bots.
- Use `cargo xtask review --help` to investigate replaced concepts and remaining callers
  (`leftovers`, `callers`), parallel entry points (`siblings`), forwarding or duplicated
  code (`forwards`, `similar`) and workarounds (`neighbours`, `history`). Account for
  every retained path.

## Git

- Use conventional commit types for branches (`<type>/<topic>`) and PR titles. The title
  becomes the squash commit.
- Pin sibling repositories by Git revision, never local path. Push sibling changes to
  the branch their pin follows (Infrastructure uses `v3`).
- Keep PRs in draft while iterating. Each push runs affected checks. Mark ready after
  review to run the affected end-to-end suites too.

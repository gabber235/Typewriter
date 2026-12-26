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

- Check with `cargo xtask check <area>...`, not with the tools behind it. `--list --base <ref>` names the
  areas a change affects. Always add `quality`, even for Markdown.
- While editing, rerun the checks the latest fix can affect, plus `quality`. Before submitting, make
  sure passing checks cover the whole diff. Run every area only for integration or a change that
  affects them all.
- Check for a running or queued verification of the same change before starting another. Queue one
  heavy command at a time per task. If you measure feedback time, include the wait and report local
  results separately from time to green CI, including reruns.
- Wrap any other heavy build or test in `cargo xtask heavy -- <command>`. All worktrees share its lock, so
  wait in the background when it is taken and never stop the holder.
- Checks generate the sources they need. For work outside a check, run `cargo xtask generate <area>...`
  for the areas you need, such as `cargo xtask generate backend`. Omit the areas to generate everything.
- Do not commit while a check runs in the same worktree. The commit hook rebuilds xtask, and the steps
  still waiting then fail to start.

## Cloud sandboxes (Boat)

- Prefer checks on the current host. If its heavy lock is busy and the wait is likely longer than a
  warm Linux run, use [the Boat helper](tools/boat.md) before joining the queue. Never duplicate a run.
- Look for the personal `typewriter-v1` sandbox with `boat list --all`. Export its ID as `BOAT_ID`
  and use `boat resume "$BOAT_ID"` if stopped. Check `boat limits` before creating another.
  Only stop a sandbox you started, once idle, unless asked to leave it running.
- Run `tools/boat-check <area>...` from the root. Review the diff and new files before uploading.
  Keep secrets and jobs unsuitable for the Linux sandbox on the current host. All worktree rules apply.
- Boat docs are at https://docs.boat.dev/llms.txt.

## Tests

- Write the failing test first, for features too.
- Prove each behaviour once, at the lowest layer that needs no mocks. Use end to end only for what
  integration cannot see.
- To make tests or CI cheaper, move a guarantee to a lower layer or a later tier instead of deleting it.

## Review

- Run one `code-health-review` per PR. Only shown harm blocks. Everything else goes on the PR's Later list.
- A second round checks only the first round's blockers. A third needs the maintainer.
- After replacing a concept, run `cargo xtask review leftovers <old names>` and account for every hit.

## Git

- Name branches `<type>/<topic>`. The PR title becomes the squash commit.
- Keep a PR in draft while you iterate, since marking it ready starts the end to end suites.
- Pin sibling repositories by Git revision, never by local path. Infrastructure's pin follows `main`.

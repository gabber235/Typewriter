# Overflow checks on Boat

Keep quick checks on the current host, including Annex. Before a heavy check, inspect the holder in
`/tmp/typewriter-heavy.lock` and recent tickets in `/tmp/typewriter-heavy.queue/`. A leftover
file alone does not establish contention. Compare the expected wait and run time with the
time to resume, sync and check remotely. Recent timings are in
`~/.local/state/typewriter/heavy.jsonl`. Once queued, let that check finish.

Use a dedicated, trusted checkout. CI has seen full panel analysis use 11 GB, beyond the
default machine's 8 GB. Start with a focused area such as `xtask`. Run platform-specific checks on a host that supports them.

## Run a check

Boat is optional. Use local checks if the current host lacks a signed-in Boat CLI.
From the repository root, find `typewriter-v1` in `boat list --all`. If stopped, run
`boat resume "$BOAT_ID"` first. Use the same base as your PR.

```sh
export BOAT_ID=bx_REPLACE_ME
git status --short --untracked-files=all
git diff --stat "$(git merge-base HEAD origin/features/v1)"
time cargo xtask check xtask --on-boat
```

Run `tools/boat-check-test` to test the handoff offline without Boat.

The results come back and count here for the files they were found with, so `cargo xtask status` shows them.
The command fails when the files here are no longer the ones it sent.

The command runs `tools/boat-check`, which includes quality. It sends a binary Git diff from the merge base with
`origin/features/v1` (override with `XTASK_BASE`) through Boat's file API. This includes
local commits, staged and unstaged changes. Review their contents for secrets. If there are
new untracked files, review them too and pass `--include-untracked` to
include **all** non-ignored files. Keep private changes local. The base must be available
from origin. No local commit or push is needed.

The helper claims the checkout, checks the Git tree hash, runs the checks, then reverses
its patch even on test failure. Dependencies and ignored build outputs stay warm. A busy
checkout returns 75. If disconnected, check `boat ps "$BOAT_ID"` and `boat history "$BOAT_ID"`
before retrying. Inspect any leftover changes and `.git/boat-check` in the sandbox before
recovering a failed cleanup. Never clear another run's lock. Recheck if the local diff changed.

## Prepare a fresh sandbox

Use `boat onboard` and `boat limits` first. Reuse a stopped sandbox when possible.
For a new personal box without dashboard credentials, run the following from the current host.

```sh
BOAT_ID=$(boat new --personal --no-env --name typewriter-v1 --json |
  jq -r 'select(.event=="ready") | .id')
export BOAT_ID
boat exec --timeout 0 "$BOAT_ID" 'set -e
git clone --depth 1 -b features/v1 https://github.com/gabber235/Typewriter.git Typewriter
cd Typewriter
curl -fsSL https://nixos.org/nix/install -o /tmp/install-nix
sh /tmp/install-nix --no-daemon --no-channel-add
. ~/.nix-profile/etc/profile.d/nix.sh
mkdir -p ~/.config/nix
cat > ~/.config/nix/nix.conf <<EOF
experimental-features = nix-command flakes
extra-substituters = https://gabber235.cachix.org https://devenv.cachix.org
extra-trusted-public-keys = gabber235.cachix.org-1:sXlzXx2H2hsyx+SA4NkiXhAVD4q0IgnditjhCEsBgXQ= devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw=
EOF
package=$(.github/actions/devenv/devenv-package.sh)
nix profile add "$package"
devenv shell -- true'
```

The public Cachix caches match CI. No write token is needed. Stop an idle box with
`boat stop "$BOAT_ID"` to retain its disk for resume. Check current retention with
`boat stop --help` before relying on it. Keep all source work locally.

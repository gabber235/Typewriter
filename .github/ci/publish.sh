#!/usr/bin/env bash
# The door in front of publishing. A release needs a green $PROOF: every test in its full form, on
# exactly the commit it releases ($COMMIT). A test in quarantine is one nobody can vouch for, so none may
# be there either.
#
# TODO: Typewriter does not publish yet. The components' own release pipelines go behind this door.
set -euo pipefail

if [[ $PROOF != success ]]; then
  echo "::notice::Nothing to publish: $COMMIT has no green proof. Start this workflow with \"prove\" to make one."
elif grep -qE '^\[\[' harness/quarantine.toml; then
  echo "::error::Nothing to publish: harness/quarantine.toml still holds a test."
  exit 1
else
  echo "::notice::$COMMIT is proven. Typewriter does not publish yet, so this stops here."
fi

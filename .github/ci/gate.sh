#!/usr/bin/env bash
# The one check to read on a pull request: whether everything the plan asked for passed. Takes the
# result of each job ($PLAN, $TITLE, $READY), the planned $PARTS and whether the change $EDITS_LIST.
#
# A run that a newer one replaced never gets here: the job is skipped when its run is cancelled. A job
# that ran into its own limit also ends as `cancelled`, and that is a failure like any other.
set -euo pipefail

failed=0
refuse() {
  echo "::error::$1"
  failed=1
}

[[ $PLAN == success ]] || refuse "The plan did not finish ($PLAN)."
[[ $TITLE == success ]] || refuse "The title does not follow the commit rules, or its check did not finish ($TITLE)."
if [[ $EDITS_LIST == true ]]; then
  refuse "Only the night writes harness/short-list.toml and harness/quarantine.toml. Take the change to them out."
fi
# The parts are skipped only when there are none: a draft, or a change that touches nothing they run.
expected=success
[[ $PARTS != '[]' ]] || expected=skipped
[[ $READY == "$expected" ]] || refuse "Not every part of the ready check passed ($READY)."
exit "$failed"

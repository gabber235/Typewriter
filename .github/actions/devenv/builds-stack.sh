#!/usr/bin/env bash
# Prints whether the end to end suites need the stack's Rust built for them in jobs of its own.
#
# A suite that builds it does so beside its Gradle build on one runner, and every suite again: the two
# took 14 minutes of a suite's 30. So they are built apart unless the suites can take them from the
# cache: there is a compiler cache ($HAS_SCCACHE), the finished builds are saved ($HAS_FINISHED_BUILDS)
# and the change leaves them as they are, which it does when it plans no `components` check ($JOBS).
set -euo pipefail

if [[ $RUNS_SUITES != true || $SUITES == '[]' ]]; then
  echo false
elif [[ $HAS_SCCACHE != true || $HAS_FINISHED_BUILDS != true ]]; then
  echo true
else
  jq 'any(.[]; .job == "components")' <<< "$JOBS"
fi

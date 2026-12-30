#!/usr/bin/env bash
# Prints whether one job generates the sources for all jobs of the run, which then restore them.
#
# Generating the panel's sources builds the Kotlin SDK and compiles build_runner, minutes a job spends
# for itself. The jobs that do it name the `flutter` cache in the plan ($JOBS and, in a run that starts
# them, $SUITES). For a single one a job apart would only add a wait. A seeding run ($SEEDS) generates
# in the job that saves the caches, since a job that restores its sources has nothing to save.
set -euo pipefail

if [[ $SEEDS == true ]]; then
  echo false
  exit
fi
if [[ $RUNS_SUITES != true ]]; then
  SUITES='[]'
fi
jq --argjson suites "$SUITES" \
  '[(. + $suites)[] | select(.caches | split(" ") | index("flutter"))] | length > 1' <<< "$JOBS"

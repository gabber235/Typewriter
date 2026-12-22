#!/usr/bin/env bash
# Prints whether this job saves the tool caches: `true` only for a seeding job ($SEEDS_CACHES) of a
# push to, or a scheduled or dispatched run on, the default branch ($EVENT on $REF).
#
# The default branch's entries are the only ones every pull request reads: GitHub lets a run read
# its own, its base branch's and the default branch's, so a stacked pull request reads no other
# branch's. Every entry shares the repository's 10 GB, and one full set takes about 5 of them. Pull
# requests once saved a set each, so three of them evicted every entry of their base branch, and
# then each new pull request started cold and saved its own copy again.
set -euo pipefail

save=false
if [[ $SEEDS_CACHES == true && $REF == refs/heads/develop ]]; then
  case "$EVENT" in
    push | schedule | workflow_dispatch) save=true ;;
  esac
fi
echo "$save"

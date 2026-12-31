#!/usr/bin/env bash
# Decides what a run does from what the change touches, on standard input as `git diff --name-status
# --no-renames` prints it. Prints `parts`, a JSON list of parts of `cargo xtask ready`, and `edits-list`,
# which is true when the change edits or removes a file only the night writes.
#
# A pull request runs the quick part: whoever made it already ran the rest with `cargo xtask ready`. A
# draft ($DRAFT) runs none. After a merge, and when started by hand ($EVERY), every part runs.
set -euo pipefail

parts=()
edits_list=false
while IFS=$'\t' read -r status file; do
  [[ -n $file ]] || continue
  case $file in
    harness/short-list.toml | harness/quarantine.toml) [[ $status == A ]] || edits_list=true ;;
  esac
  case $file in
    # The site's Markdown is its source.
    documentation/*) parts=(fast) ;;
    # Any other Markdown documents the code.
    *.md) ;;
    *) parts=(fast) ;;
  esac
done

[[ ${DRAFT:-false} != true ]] || parts=()
[[ ${EVERY:-false} != true ]] || parts=(fast kotlin panel rust journeys-browser journeys-game)
echo "parts=$(jq -cn '$ARGS.positional' --args "${parts[@]}")"
echo "edits-list=$edits_list"

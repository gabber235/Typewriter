#!/usr/bin/env bash
# Decides what a pull request runs from what it changes, on standard input as `git diff --name-status
# --no-renames` prints it. Prints `parts`, a JSON list of the parts of `cargo xtask ready` that the change
# can touch, and `edits-list`, which is true when it changes or removes a file only the night writes.
#
# A draft ($DRAFT) runs no part. A run started by hand has no change to read ($EVERY) and runs them all.
set -euo pipefail

declare -A wanted=()
want() { for part in "$@"; do wanted[$part]=1; done; }
every=(fast kotlin panel rust journeys-browser journeys-game)

edits_list=false
[[ ${EVERY:-false} != true ]] || want "${every[@]}"
while IFS=$'\t' read -r status file; do
  case $file in
    harness/short-list.toml | harness/quarantine.toml) [[ $status == A ]] || edits_list=true ;;
  esac
  case $file in
    # The site's Markdown is its source.
    documentation/*) want fast ;;
    # Any other Markdown documents the code.
    *.md) ;;
    # The harness, the toolchain, CI, and the protocol, which every part compiles.
    xtask/* | harness/* | .cargo/* | .github/* | devenv.* | nix/* | skir-src/* | skir.yml | package.json | bun.lock | services/protocol/*)
      want "${every[@]}"
      ;;
    services/*) want fast kotlin journeys-browser journeys-game ;;
    backend/*) want fast rust journeys-browser journeys-game ;;
    panel/*) want fast panel journeys-browser ;;
    rules/* | rule-tests/* | sgconfig.yml | commit-scopes.json | secretspec.toml) want fast ;;
  esac
done

parts=()
if [[ ${DRAFT:-false} != true ]]; then
  for part in "${every[@]}"; do
    [[ -z ${wanted[$part]:-} ]] || parts+=("$part")
  done
fi
echo "parts=$(jq -cn '$ARGS.positional' --args "${parts[@]}")"
echo "edits-list=$edits_list"

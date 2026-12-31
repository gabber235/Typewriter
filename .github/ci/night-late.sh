#!/usr/bin/env bash
# Prints `late=true` when the last night is older than 36 hours and nobody was told yet. GitHub can drop
# a timer without a word, so the pull requests of the day notice it.
#
# A status on the last night's commit remembers that it was told: it belongs to that night, so the next
# late one is told again. Of two pull requests at the same moment, the one with the older status tells.
set -euo pipefail

context="night-late"
night=$(gh api "repos/$GITHUB_REPOSITORY/commits/test-history" 2> /dev/null \
  --jq '[.sha, (.commit.committer.date | fromdateiso8601)] | @tsv') || {
  echo "late=false"
  exit
}
read -r commit finished <<< "$night"
now=${NOW:-$(date +%s)}

told() {
  gh api "repos/$GITHUB_REPOSITORY/commits/$commit/statuses?per_page=100" \
    --jq "[.[] | select(.context == \"$context\") | .id] | min // empty"
}

late=false
if ((now - finished > 36 * 3600)) && [[ -z $(told) ]]; then
  mine=$(gh api "repos/$GITHUB_REPOSITORY/statuses/$commit" -f state=failure -f context=$context \
    -f description="No night has finished since this one" --jq .id)
  [[ $(told) != "$mine" ]] || late=true
fi
echo "late=$late"
echo "hours=$(((now - finished) / 3600))"

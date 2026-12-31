#!/usr/bin/env bash
# The branch `test-history`, which holds what the nights measured and nothing else.
#
#   history.sh take <folder>            checks it out into a folder, empty before the first night
#   history.sh keep <folder> <message>  commits what is in the folder and pushes it
#   history.sh list <branch> <message>  commits the new short list and quarantine to a branch
set -euo pipefail

bot=(-c user.name=github-actions[bot] -c user.email=41898282+github-actions[bot]@users.noreply.github.com -c core.hooksPath=/dev/null)
command=$1
shift
case $command in
  take)
    if git fetch --quiet --depth 1 origin test-history 2> /dev/null; then
      git worktree add --quiet -B test-history "$1" FETCH_HEAD
    else
      git worktree add --quiet --orphan -b test-history "$1"
    fi
    ;;
  keep)
    git -C "$1" add --all
    git -C "$1" diff --cached --quiet || git -C "$1" "${bot[@]}" commit --quiet -m "$2"
    git -C "$1" push --quiet origin HEAD:refs/heads/test-history
    ;;
  list)
    branch=$1
    lists=()
    for file in harness/short-list.toml harness/quarantine.toml; do
      [[ -z $(git status --porcelain -- "$file") ]] || lists+=("$file")
    done
    if ((${#lists[@]} == 0)); then
      echo "The list stays as it is."
      exit
    fi
    kept=$(mktemp -d)
    trap 'rm -rf "$kept"' EXIT
    cp --parents "${lists[@]}" "$kept"
    # The branch moved on while the night ran. Nobody else edits these files, so they go on top of
    # whatever it is now; a merge between the fetch and the push is why it tries again.
    for _ in 1 2 3 4 5; do
      git fetch --quiet origin "$branch"
      tree=$(mktemp -d)/tree
      git worktree add --quiet --detach "$tree" FETCH_HEAD
      cp -r "$kept/." "$tree"
      git -C "$tree" add -- "${lists[@]}"
      if git -C "$tree" diff --cached --quiet; then pushed=true; else
        git -C "$tree" "${bot[@]}" commit --quiet -m "$2"
        git -C "$tree" push --quiet origin "HEAD:refs/heads/$branch" && pushed=true || pushed=false
      fi
      git worktree remove --force "$tree"
      [[ $pushed != true ]] || exit 0
    done
    echo "::error::the new list could not be pushed to $branch"
    exit 1
    ;;
esac

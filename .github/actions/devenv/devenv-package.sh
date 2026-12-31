#!/usr/bin/env bash
# Prints the devenv package to install: the one in the nixpkgs commit that ./devenv.lock locks for
# the shell.
#
# `nixpkgs#devenv` is whatever nixpkgs is newest, so one that could not build devenv failed every
# run. It is never a fallback: a lock without a commit is an error.
set -euo pipefail

if ! jq -er '
  . as $lock
  | $lock.nodes[$lock.nodes[$lock.root].inputs.nixpkgs].locked
  | select(.type == "github")
  | select(.owner | test("\\A[A-Za-z0-9._-]+\\z"))
  | select(.repo | test("\\A[A-Za-z0-9._-]+\\z"))
  | select(.rev | test("\\A[0-9a-f]{40}\\z"))
  | "github:\(.owner)/\(.repo)/\(.rev)#devenv"
' devenv.lock; then
  echo "::error::devenv.lock pins no nixpkgs commit to install devenv from" >&2
  exit 1
fi

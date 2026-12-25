#!/usr/bin/env bash
# Prints the devenv package to install: the one in the nixpkgs commit that ./devenv.lock locks for
# the shell. Nix reads the lock, since it is the only tool a machine about to install devenv has.
#
# `nixpkgs#devenv` is whatever nixpkgs is newest, so one that could not build devenv failed every
# run. It is never a fallback: a lock without a commit is an error.
set -euo pipefail

if ! package=$(nix --extra-experimental-features nix-command eval --impure --raw --expr '
  let
    lock = builtins.fromJSON (builtins.readFile ./devenv.lock);
    source = lock.nodes.${lock.nodes.${lock.root}.inputs.nixpkgs}.locked;
    matches = pattern: value: builtins.match pattern value != null;
  in
  assert source.type == "github";
  assert matches "[A-Za-z0-9._-]+" source.owner;
  assert matches "[A-Za-z0-9._-]+" source.repo;
  assert matches "[0-9a-f]{40}" source.rev;
  "github:${source.owner}/${source.repo}/${source.rev}#devenv"
'); then
  echo "::error::devenv.lock pins no nixpkgs commit to install devenv from" >&2
  exit 1
fi
echo "$package"

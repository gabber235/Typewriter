#!/usr/bin/env bash
set -euo pipefail

entrypoints=(panel/.dart_tool/build/entrypoint panel/testkit/.dart_tool/build/entrypoint)
seal=.xtask/panel-builders.sha256

# build_runner checks its inputs but can try to run a truncated program after a partial restore.
sums() {
  local entrypoint
  pwd -P || return
  for entrypoint in "${entrypoints[@]}"; do
    sha256sum "$entrypoint"/build.dart{,.aot,.aot.deps,.aot.digest,.aot.digest.stamp} || return
  done
}

case "$1" in
  seal)
    mkdir -p .xtask
    sums > "$seal"
    ;;
  check)
    if [[ -f $seal ]] && current=$(sums 2>/dev/null) && [[ $current == "$(<"$seal")" ]]; then
      echo "Reusing the panel's compiled builders"
    else
      rm -rf "${entrypoints[@]}" "$seal"
      echo "No intact compiled builders for the panel, so it compiles them"
    fi
    ;;
  *)
    echo "usage: $0 seal|check" >&2
    exit 2
    ;;
esac

#!/usr/bin/env bash
set -euo pipefail

cd "${1:-.}"

# Git excludes ignored build output even when .ignore exposes it to fd and rg.
git ls-files --cached --others --exclude-standard -- services backend panel/lib skir-src |
  rg '\.(kt|java|ts|rs|surql|dart|skir)$' |
  rg -v '(^|/)(test|tests|testing|testFixtures|gameTest|test_support|skirout|build)/' |
  rg -v '/(test_support|tests|[^/]+_test)\.rs$|\.(generated|g|gr|freezed)\.dart$' |
  while IFS= read -r path; do
    if [[ -f "$path" ]]; then printf '%s\n' "$path"; fi
  done | sort -u

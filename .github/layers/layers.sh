#!/usr/bin/env bash
# What CI's jobs start from: archives on GitHub's registry, unpacked onto the runner at the paths they
# were packed from. One package per layer, so a job takes only what it reads.
#
#   layers.sh pull <kind>        unpacks the layers a kind of job starts from; exits 3 when its tools
#                                are not packed for this commit, and the job then builds them itself
#   layers.sh push <layer>...    packs layers from this machine, each unless it is there already
#   layers.sh missing <layer>... prints those not packed for this commit's inputs
#   layers.sh tag <layer>        prints the tag of a layer for this commit's inputs
#
# A layer with inputs is found by their content, so a job takes what another one made from the same
# files, whatever branch that was. `latest` is the night's and stands in where a close one still saves
# work. A layer without inputs has only that one, and a job that had to do without fills it. Tools never
# stand in: another version of a tool proves nothing.
#
# Not GitHub's Actions cache: it holds 10 GB for the whole repository, these take more, and what one
# pull request saves there no other one can read.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
here=$PWD/.github/layers
repository=${LAYERS_REPOSITORY:-${GITHUB_REPOSITORY:-gabber235/typewriter}-ci}
repository=${repository,,}
registry=${LAYERS_REGISTRY:-https://ghcr.io}
host=${registry#*://}
# The root archives are unpacked below, and what writes the tools there, which need root.
root=${LAYERS_ROOT:-/}
sudo=${LAYERS_SUDO-sudo}
scratch=$(mktemp -d "${RUNNER_TEMP:-/tmp}/layers.XXXXXX")
trap 'rm -rf "$scratch"' EXIT

TOOLS=(base checks jvm services flutter desktop)

# The layers each kind of job starts from. Kotlin has Flutter and the panel has the JDK because each
# makes the other's generated sources again when no job has made them yet.
layers_of() {
  case $1 in
    title) echo base xtask ;;
    fast) echo base checks services xtask sources sccache ;;
    kotlin | scale) echo base jvm services flutter xtask gradle gradle-outputs pub sources panel-builders ;;
    panel) echo base jvm flutter xtask pub sources panel-builders ;;
    rust) echo base checks services xtask sources sccache ;;
    journeys-browser | desktop) echo base jvm services flutter desktop xtask gradle gradle-outputs pub sources panel-builders builds ;;
    journeys-game) echo base jvm services desktop xtask gradle gradle-outputs sources builds ;;
    judge) echo base checks jvm services flutter desktop xtask gradle gradle-outputs pub sources panel-builders builds ;;
    # The full deployment needs devenv itself, so it takes no tools.
    full) echo xtask gradle pub sources panel-builders builds ;;
    *) echo "::error::no kind of job is named $1" >&2; exit 2 ;;
  esac
}

is_tool() { [[ " ${TOOLS[*]} " == *" $1 "* ]]; }

# Whether a layer lies outside the job's own folders. Flutter does not: it unpacks its SDK into the home.
needs_root() { is_tool "$1" && [[ $1 != flutter ]]; }

toolchain=(devenv.nix devenv.yaml devenv.lock nix)

# The files that decide what a layer holds; nothing for a layer that only has a newest version.
inputs_of() {
  case $1 in
    base | checks | jvm | services | flutter | desktop) printf '%s\n' "${toolchain[@]}" .github/layers ;;
    xtask) printf '%s\n' "${toolchain[@]}" .cargo xtask/Cargo.lock ;;
    gradle)
      printf '%s\n' .github/layers ':(glob)services/**/*.gradle.kts' services/libs.versions.toml \
        services/gradle/wrapper/gradle-wrapper.properties
      ;;
    # Another build script or plugin makes Gradle run nearly every task again.
    gradle-outputs)
      printf '%s\n' .github/layers services/build-logic ':(glob)services/**/*.gradle.kts' \
        services/libs.versions.toml
      ;;
    pub) printf '%s\n' ':(glob)panel/**/pubspec.lock' ;;
    panel-builders)
      printf '%s\n' "${toolchain[@]}" panel/build.yaml panel/pubspec.yaml panel/pubspec.lock \
        panel/testkit/build.yaml panel/testkit/pubspec.yaml panel/testkit/pubspec.lock
      ;;
    # The last one decides what a build's stamp holds, so a layer from before a change to it fits no job.
    builds)
      printf '%s\n' "${toolchain[@]}" .github/layers xtask/src/cargo_build.rs .cargo backend skir-src skir.yml package.json bun.lock services/protocol
      ;;
    sccache | sources) ;;
    *) echo "::error::no layer is named $1" >&2; exit 2 ;;
  esac
}

tag_of() {
  local inputs
  mapfile -t inputs < <(inputs_of "$1")
  if ((${#inputs[@]} == 0)); then
    echo latest
  else
    git ls-files -s -- "${inputs[@]}" | sha256sum | cut -c 1-32
  fi
}

# The absolute paths a layer holds, one per line.
paths_of() {
  case $1 in
    base | checks | jvm | services | flutter | desktop) "$here/tools.sh" "$1" ;;
    xtask) printf '%s\n' ~/.cargo/registry/index ~/.cargo/registry/cache ~/.cargo/git/db "$PWD/xtask/target/debug" ;;
    gradle) printf '%s\n' ~/.gradle/caches/modules-2 ~/.gradle/wrapper ~/.gradle/jdks ;;
    gradle-outputs) printf '%s\n' ~/.gradle/caches/build-cache-1 ;;
    pub) printf '%s\n' ~/.pub-cache ;;
    sccache) printf '%s\n' ~/.cache/sccache ;;
    sources) printf '%s\n' "$PWD/.xtask/sources" ;;
    builds) printf '%s\n' "$PWD/.xtask/builds" ;;
    panel-builders)
      printf '%s\n' "$PWD/panel/.dart_tool/build/entrypoint" "$PWD/panel/testkit/.dart_tool/build/entrypoint" \
        "$PWD/.xtask/panel-builders.sha256"
      ;;
  esac
}

# A request to the registry, signed in when the job has a token.
fetch() {
  local layer=$1 auth=()
  shift
  if [[ ! -f $scratch/$layer.auth ]]; then
    : > "$scratch/$layer.auth"
    if [[ -n ${GITHUB_TOKEN:-} ]]; then
      curl -fsS --retry 3 -u "x:$GITHUB_TOKEN" \
        "$registry/token?service=$host&scope=repository:$repository/$layer:pull" \
        | jq -r '"header = \"Authorization: Bearer \(.token)\""' > "$scratch/$layer.auth" || return
    fi
  fi
  [[ -s $scratch/$layer.auth ]] && auth=(--config "$scratch/$layer.auth")
  curl -fsSL --retry 5 --retry-all-errors --connect-timeout 10 "${auth[@]}" "$@"
}

# The digest of the archive under a tag; fails when there is none. Not retried, since most often that
# answer means the layer was never packed.
digest_of() {
  fetch "$1" --retry 0 \
    -H 'Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json' \
    "$registry/v2/$repository/$1/manifests/$2" 2> /dev/null | jq -er '.layers[0].digest'
}

pull_layer() {
  local layer=$1 tag digest found='' started=$SECONDS archive=$scratch/$1.tar.zst as=$sudo
  for tag in "$(tag_of "$layer")" latest; do
    if digest=$(digest_of "$layer" "$tag"); then
      found=$tag
      break
    fi
    ! is_tool "$layer" || break
  done
  if [[ -z $found ]]; then
    echo "$layer: not packed for this commit"
    return 3
  fi
  # To a file first: a dropped download is fetched again, and an archive cut short never unpacks. Not
  # overwritten when unpacking: two tool layers can hold the same store path at the same moment.
  fetch "$layer" -o "$archive" "$registry/v2/$repository/$layer/blobs/$digest"
  echo "${digest#sha256:}  $archive" | sha256sum --check --quiet
  local size
  size=$(($(stat -c %s "$archive") / 1000000))
  # Root would own the folders it makes on the way, and the job could not write next to what it unpacked.
  needs_root "$layer" || as=''
  zstd -dc "$archive" | $as tar -xp --skip-old-files -C "$root" -f -
  rm "$archive"
  echo "$layer: $size MB in $((SECONDS - started)) s ($([[ $found == latest ]] && echo the newest || echo the same inputs))"
  echo "$found" > "$scratch/$layer.found"
}

pull() {
  local kind=$1 layers layer missing=0
  layers=$(layers_of "$kind")
  pull_all() {
    local -A running=()
    local code
    for layer in "$@"; do
      pull_layer "$layer" &
      running[$layer]=$!
    done
    for layer in "${!running[@]}"; do
      code=0
      wait "${running[$layer]}" || code=$?
      if ((code == 0)); then continue; fi
      if is_tool "$layer"; then
        missing=3
      elif ((code != 3)); then
        # Only slower: the job makes or downloads what the layer holds.
        echo "::warning::the layer $layer did not arrive, so this job starts without it"
      fi
    done
  }
  # shellcheck disable=SC2086
  pull_all $layers
  # Rust builds of the same inputs leave nothing to compile, so only a job without them takes the
  # compiler cache.
  if [[ " $layers " == *" builds "* && $(cat "$scratch/builds.found" 2> /dev/null) != "$(tag_of builds)" ]]; then
    pull_all sccache
    layers+=" sccache"
  fi
  # The start action starts the compiler cache where this folder is, so without a layer it starts empty.
  [[ " $layers " != *" sccache "* ]] || mkdir -p ~/.cache/sccache
  [[ -d .xtask/sources ]] && sources_kept > .xtask/sources-pulled
  return "$missing"
}

# The sets of generated sources on this machine, one `<recipe>/<generator>/<digest>` per line.
sources_kept() {
  find .xtask/sources -mindepth 4 -maxdepth 4 -name manifest -printf '%P\n' 2> /dev/null | LC_ALL=C sort
}

# Adds what other jobs packed meanwhile, and leaves out what no job used for longest.
join_sources() {
  local generator
  # In the background, where a failing step still ends it: after `||` a function runs past its errors.
  pull_layer sources &
  wait $! || true
  for generator in .xtask/sources/*/*/; do
    # `used` or the manifest, whichever is newer, dates a set (xtask/src/shared_sources.rs).
    find "$generator" -mindepth 2 -maxdepth 2 \( -name used -o -name manifest \) -printf '%T@ %h\n' \
      | sort -rn | awk '!seen[$2]++ { print $2 }' | tail -n +25 | xargs -r rm -r
  done
}

# How many crates this job compiled that its compiler cache did not have.
compiled() {
  "${RUSTC_WRAPPER:-false}" --show-stats --stats-format json 2> /dev/null \
    | jq '[.stats.cache_misses.counts[]] | add // 0' || echo 0
}

# Whether there is anything to pack that the registry does not have.
is_new() {
  local most=100
  [[ ${LAYERS_NIGHT:-false} != true ]] || most=0
  case $1 in
    sources) [[ $(sources_kept) != "$(cat .xtask/sources-pulled 2> /dev/null)" ]] ;;
    # A job always compiles what its change touches; past that, the cache lacked what every job needs.
    sccache) (($(compiled) > most)) ;;
    # The night's holds everything as it is merged, which one with the same build scripts drifts away from.
    gradle-outputs) [[ ${LAYERS_NIGHT:-false} == true ]] || ! digest_of "$1" "$(tag_of "$1")" > /dev/null ;;
    # Both builds of the stack, or a job that was cut short would leave the next ones half of them.
    builds)
      [[ -f .xtask/builds/typewriter-stack.stamp && -f .xtask/builds/components.stamp ]] \
        && ! digest_of "$1" "$(tag_of "$1")" > /dev/null
      ;;
    *) ! digest_of "$1" "$(tag_of "$1")" > /dev/null ;;
  esac
}

push_layer() {
  local layer=$1 tag archive=$scratch/$1.tar.zst paths=$scratch/$1.paths path started=$SECONDS
  tag=$(tag_of "$layer")
  if ! is_new "$layer"; then
    echo "$layer: nothing new to pack"
    return
  fi
  [[ $layer != sources ]] || join_sources
  paths_of "$layer" | while read -r path; do
    [[ ! -e $path ]] || echo "${path#/}"
  done > "$paths"
  if [[ ! -s $paths ]]; then
    echo "::warning::nothing to pack for the layer $layer"
    return
  fi
  tar -c -C / --files-from="$paths" | zstd -q -T0 -6 -o "$archive"
  crane append --oci-empty-base -f "$archive" -t "$host/$repository/$layer:$tag" > /dev/null
  # Only the night moves `latest`: it packs what is merged, not what a pull request tries.
  if [[ $tag != latest && ${LAYERS_NIGHT:-false} == true ]]; then
    crane tag "$host/$repository/$layer:$tag" latest
  fi
  echo "$layer: packed $(($(stat -c %s "$archive") / 1000000)) MB in $((SECONDS - started)) s"
  rm "$archive"
}

push() {
  local layer failed=0
  if [[ -n ${GITHUB_TOKEN:-} ]]; then
    crane auth login "$host" -u x --password-stdin <<< "$GITHUB_TOKEN" 2> /dev/null
  fi
  # One after another: each takes every core to pack and the disk to hold.
  for layer in "$@"; do
    push_layer "$layer" &
    if ! wait $!; then
      echo "::warning::the layer $layer was not packed, so later jobs start without it"
      failed=1
    fi
  done
  return "$failed"
}

command=$1
shift
case $command in
  pull | push) "$command" "$@" ;;
  missing) for layer in "$@"; do ! is_new "$layer" || echo "$layer"; done ;;
  tag) tag_of "$1" ;;
  *) echo "::error::layers.sh has no command $command" >&2; exit 2 ;;
esac

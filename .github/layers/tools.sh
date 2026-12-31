#!/usr/bin/env bash
# Prints the paths of a layer of tools: the store paths it needs beyond the base layer's, taken from
# the devenv shell, so CI runs the versions a developer runs. What no job reads stays out: the Flutter
# archive, debuggers, editor servers and the cluster's tools.
#
# It also writes the shell's environment to /opt/typewriter, which `in-shell` enters on a runner.
set -euo pipefail

layer=$1
settings=${TOOLS_SETTINGS:-/opt/typewriter}
scratch=$(mktemp -d "${RUNNER_TEMP:-/tmp}/tools.XXXXXX")
trap 'rm -rf "$scratch"' EXIT

# The environment of a devenv shell entered from an empty one, so nothing of this job is in it.
environment() {
  # shellcheck disable=SC2016
  env -i HOME="$HOME" USER="${USER:-runner}" PATH="$PATH" CI=true TERM=dumb \
    devenv ${1:+--profile "$1"} shell -- bash -c 'env -0 > "$1"' _ "$scratch/environment" > /dev/null
  cat "$scratch/environment"
}

# The variables a tool reads. The rest is devenv's own bookkeeping and stdenv's build description.
variables='^(AR|AS|CC|CXX|LD|NM|OBJCOPY|OBJDUMP|RANLIB|READELF|SIZE|STRINGS|STRIP)(_FOR_BUILD)?$|^(NIX_(CC|BINTOOLS|CFLAGS|LDFLAGS|HARDENING|ENFORCE|NO_SELF|PKG_CONFIG)|CARGO_TARGET_|PKG_CONFIG|CMAKE_|GDK_|GSETTINGS_|LIBGL_|VK_|__EGL_|__GLX_|ALSOFT_)|^(JAVA_HOME|FLUTTER_ROOT|PYTHONPATH|NATS_SERVER_BIN|LD_LIBRARY_PATH|LOCALE_ARCHIVE|XDG_DATA_DIRS|EVIDENCE_FONT|CHROME_EXECUTABLE)$'

# Writes <profile>.env, which a shell sources, and <profile>.path, one folder per line in their order.
write_settings() {
  local name=$1 entry
  environment "${2:-}" > "$scratch/$name"
  : > "$scratch/$name.env"
  while IFS= read -r -d '' entry; do
    [[ ${entry%%=*} =~ $variables && $entry != *$'\n'* ]] || continue
    printf 'export %s=%q\n' "${entry%%=*}" "${entry#*=}" >> "$scratch/$name.env"
  done < "$scratch/$name"
  tr '\0' '\n' < "$scratch/$name" | sed -n 's/^PATH=//p' | tr ':' '\n' | grep '^/nix/store/' > "$scratch/$name.path"
}

value() { (
  # shellcheck disable=SC1090
  source "$scratch/$1.env"
  printf '%s' "${!2:-}"
); }

# The packages on a shell's PATH whose name, without hash, starts with one of these.
packages() {
  sed -nE "s#^(/nix/store/[a-z0-9]{32}-($2)[^/]*)/.*#\1#p" "$scratch/$1.path"
}

store_paths() { grep -oE '/nix/store/[a-z0-9]{32}-[^/:; ]+' || true; }

closure() {
  local path
  sort -u | while read -r path; do
    [[ ! -e $path ]] || echo "$path"
  done | xargs -r nix-store --query --requisites | LC_ALL=C sort -u
}

base='gcc-|glibc-|coreutils|binutils|bash|rust-stable|gnumake|bun-|clang-wrapper|pkg-config|findutils|diffutils|gnused|gnugrep|gawk|gnutar|gzip|bzip2|patch-|xz-|file-|python3-|sccache|go-containerregistry'

base_closure() {
  {
    packages base "$base"
    for name in LD_LIBRARY_PATH LOCALE_ARCHIVE CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER; do
      value base "$name" | store_paths
    done
  } | closure
}

beyond_base() { LC_ALL=C comm -13 <(base_closure) <(closure); }

keep_settings() {
  ${LAYERS_SUDO-sudo} install -D -m 644 -t "$settings" "$scratch/$1.env" "$scratch/$1.path"
  printf '%s\n' "$settings/$1.env" "$settings/$1.path"
}

write_settings base
case $layer in
  base)
    keep_settings base
    base_closure
    ;;
  checks) packages base 'ast-grep|yamllint|python3\.[0-9]+-yamllint|kubeconform|kustomize|nodejs|typewriter-rustc-cache' | beyond_base ;;
  jvm) packages base 'openjdk' | beyond_base ;;
  services) packages base 'nats-server|surreal|wash|toxiproxy|otelcol' | beyond_base ;;
  flutter)
    # The unpacked SDK, with what the panel's targets download on first use. Its launcher stays out,
    # since that holds the archive, 1.5 GB, only to unpack it.
    devenv shell -- flutter precache --linux --web > /dev/null
    value base FLUTTER_ROOT
    echo
    ;;
  desktop)
    write_settings e2e e2e
    keep_settings e2e
    {
      packages e2e 'xvfb|cmake|ninja|xdg-user-dirs|chromedriver|ffmpeg-full|glib-|dbus|gettext'
      # What only this profile's variables name: libraries, headers, drivers and the browser.
      comm -13 <(store_paths < "$scratch/base.env" | sort -u) <(store_paths < "$scratch/e2e.env" | sort -u)
    } | beyond_base
    ;;
esac

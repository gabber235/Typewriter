# Cargo invokes this wrapper inside the local development shell.
{ pkgs }:
let
  socketPrefix = pkgs.lib.optionalString pkgs.stdenv.isLinux "\\x00";
in
pkgs.writeShellApplication {
  name = "typewriter-rustc-cache";
  text = ''
    # Worktree crates can read local files that Cargo does not include in the cache key.
    if [[ $1 != -* ]]; then
      cargo_home="$(CDPATH="" cd -P -- "''${CARGO_HOME:-$HOME/.cargo}" 2>/dev/null && pwd -P)" || exec "$@"
      directory="$(pwd -P)" || exec "$@"
      if [[ $directory != "$cargo_home"/* ]]; then
        exec "$@"
      fi
    fi

    cache="''${XDG_CACHE_HOME:-$HOME/.cache}/typewriter/sccache"
    if ! mkdir -p "$cache"; then
      exec "$@"
    fi
    export SCCACHE_DIR="$cache" SCCACHE_CACHE_SIZE=5G
    # Give each sccache version its own server. On Linux, an abstract socket ensures that
    # only one concurrent compiler can start it. macOS uses a filesystem socket, where
    # concurrent starts can replace the socket and leave extra servers running.
    export SCCACHE_SERVER_UDS='${socketPrefix}'"$cache/${pkgs.sccache.version}.sock"
    # The server can outlive the shell that created its temporary directory.
    export TMPDIR=/tmp
    # Ignore checkout-specific install and output paths when keying shared dependencies.
    unset CARGO_INSTALL_ROOT CARGO_TARGET_DIR

    if [[ $1 == -* ]]; then
      exec ${pkgs.sccache}/bin/sccache "$@"
    fi
    status=0
    ${pkgs.sccache}/bin/sccache "$@" || status=$?
    # Exit 2 indicates a wrapper failure. Propagate compiler failures unchanged.
    if [[ $status == 2 ]]; then
      exec "$@"
    fi
    exit "$status"
  '';
}

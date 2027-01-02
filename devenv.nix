# The Typewriter toolchain: every pinned tool, plus which xtask command each git hook runs.
# Commands live in `cargo xtask` (xtask/src/main.rs).
{ pkgs, config, inputs, ... }:
let
  pins = import ./nix { inherit pkgs; };
  rustc-cache = import ./nix/rustc-cache.nix { inherit pkgs; };
  # Flutter beta: the panel tracks the newest Dart and Flutter releases.
  flutter = inputs.flutter-overlay.packages.${pkgs.stdenv.hostPlatform.system}.beta;
in
{
  packages = [
    flutter # `devenv update flutter-overlay` moves it to the newest release
    pins.nats-server
    pins.surreal
    pins.surrealkit
    pins.wash
    pkgs.bun # Skir code generation and checks, and the documentation site's package manager
    pkgs.nodejs_24 # runs Astro, which builds the documentation site (`cargo xtask ready`)
    pkgs.toxiproxy # the faults link of the worktree stack (`cargo xtask stack`)
    pkgs.opentelemetry-collector-contrib # otelcol-contrib, the worktree stack's span collector
    pkgs.chromedriver # `cargo xtask e2e panel-web`
    pkgs.jdk25 # runs Gradle; project JDKs come from Gradle toolchains
    pkgs.kustomize
    pkgs.kubeconform
    pkgs.yamllint
    pkgs.kubectl
    pkgs.k3d
    pkgs.fluxcd # `cargo xtask cluster ci` bootstraps Flux
    pkgs.crane
    pkgs.ast-grep # project rules (sgconfig.yml), run by `cargo xtask review`
    pkgs.sccache # CI's Rust compiler cache (.github/layers/compiler-cache.sh)
    pkgs.zstd # packs the tools CI jobs start from (.github/layers/layers.sh)
    rustc-cache
    # Secrets (secretspec.toml): the CLI maintainers set values with and CI reads its cache token
    # with, at the version of xtask's secretspec crate, and the 1Password CLI its vault provider calls.
    pkgs.secretspec
    pkgs._1password-cli
    # `cargo xtask evidence` records with it on Linux.
    # The full build: the default one leaves out the x11grab input the recorder captures with.
    pkgs.ffmpeg-full
  ];

  # Xcode and the macOS SDK come from the system: Flutter's native asset builds and
  # `flutter build macos` call Xcode's xcrun, which the Nix SDK does not provide.
  apple.sdk = null;

  # Unpacks the Flutter SDK into ~/.cache/flutter-overlay on first entry and exports FLUTTER_ROOT
  # to it: `dart` does not know the Flutter it belongs to, so pub cannot resolve `sdk: flutter`
  # packages (`dart run build_runner` in the panel) without being told where Flutter is.
  #
  # Preserve explicit local overrides. The CI workflow configures its own caches.
  enterShell = ''
    ${flutter.shellHook}
    if [[ -z "''${CI:-}" ]]; then
      export RUSTC_WRAPPER="''${RUSTC_WRAPPER-${rustc-cache}/bin/typewriter-rustc-cache}"
      # The Gradle conventions exclude local tests and path-dependent diagnostics.
      export GRADLE_OPTS="-Dorg.gradle.caching=true ''${GRADLE_OPTS:-}"
    fi
  '';

  env = {
    NATS_SERVER_BIN = "${pins.nats-server}/bin/nats-server";
    # stdenv puts the derivation's own `lib` folder on every link's rpath. A shell's derivation is
    # never built, so that folder never exists, but its path names the shell: every procedural
    # macro the base shell and the e2e profile link would differ by it, and with it the sccache
    # key of every crate that uses one (.github/layers).
    NIX_NO_SELF_RPATH = "1";
  };

  # The end to end suites on Linux (CI): `devenv --profile e2e shell`. The virtual display and
  # recorder `cargo xtask evidence` runs, software OpenGL and Vulkan for the Flutter desktop app and
  # the browser for panel web. llvmpipe and lavapipe need no host driver, so no apt packages are
  # involved. A profile, so the jobs that run no suite do not download them.
  profiles.e2e.module = pkgs.lib.mkIf pkgs.stdenv.isLinux {
    # The captions of a recording; a fixed file, so every run draws them the same.
    env.EVIDENCE_FONT = "${pkgs.dejavu_fonts}/share/fonts/truetype/DejaVuSans.ttf";
    # devenv's Rust module points CARGO_INSTALL_ROOT into each profile's own state folder, and
    # sccache hashes every CARGO_* variable into its keys, so the suites' Rust builds would miss
    # every entry the base shell's checks wrote (.github/layers). The base shell's folder
    # is kept; nothing here uses `cargo install`. What it links matches the base shell's
    # byte for byte through NIX_NO_SELF_RPATH above.
    enterShell = pkgs.lib.mkAfter ''
      export CARGO_INSTALL_ROOT=${pkgs.lib.escapeShellArg "${config.devenv.root}/.devenv/state/cargo-install"}
    '';
    packages = [
      pkgs.xvfb
      pkgs.mesa
      pkgs.vulkan-loader
      pkgs.gtk3
      # The panel's Linux build: `flutter build linux` generates with CMake for Ninja, and the
      # shell's clang and pkg-config compile it, so nothing comes from the runner image.
      pkgs.cmake
      pkgs.ninja
      # The panel's Linux build links flutter_secure_storage_linux against it.
      pkgs.libsecret
      # path_provider finds the panel's documents folder through `xdg-user-dir`, which a runner
      # image need not have.
      pkgs.xdg-user-dirs
      pkgs.chromium
      # Encrypts what the full deployment printed, which can hold secrets (`cargo xtask night run`).
      pkgs.age
    ];
    env = {
      LIBGL_DRIVERS_PATH = "${pkgs.mesa}/lib/dri";
      __EGL_VENDOR_LIBRARY_DIRS = "${pkgs.mesa}/share/glvnd/egl_vendor.d";
      VK_ICD_FILENAMES = "${pkgs.mesa}/share/vulkan/icd.d/lvp_icd.${pkgs.stdenv.hostPlatform.parsed.cpu.name}.json";
      # GTK 3 on X11 makes its GL contexts through GLX, and Nix's libglvnd looks for the vendor
      # library in /run/opengl-driver, which only NixOS has; Mesa's libGLX_mesa is named here.
      __GLX_VENDOR_LIBRARY_NAME = "mesa";
      # The game clients' SDL and LWJGL open the X libraries, libGL through libglvnd and libvulkan
      # by name, and their XTest input opens libX11 and libXtst, so all of them are on the path.
      LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath [
        pkgs.mesa
        pkgs.libglvnd
        pkgs.vulkan-loader
        pkgs.libx11
        pkgs.libxext
        pkgs.libxcursor
        pkgs.libxi
        pkgs.libxrandr
        pkgs.libxfixes
        pkgs.libxscrnsaver
        pkgs.libxtst
        pkgs.libxkbcommon
      ];
      # OpenAL Soft finds no audio device on a virtual display; its null device keeps the game
      # clients' sound engine running.
      ALSOFT_DRIVERS = "null";
      # Flutter's web device looks for Chrome here; chromedriver drives the same browser.
      CHROME_EXECUTABLE = "${pkgs.chromium}/bin/chromium";
    };
  };

  languages.rust = {
    enable = true;
    channel = "stable";
    version = "1.101.0";
    targets = [ "wasm32-wasip2" ];
    components = [
      "rustc"
      "cargo"
      "clippy"
      "rustfmt"
      "rust-src"
    ];
  };

  # languages.rust brings the C tools its crates link with. The only C++ here is Flutter's generated
  # runners, so the editor server stays out.
  languages.c.lsp.enable = false;

  # Hook rules live in xtask (xtask/src/hooks); devenv installs the hooks on shell entry.
  # The script brings its own tools, so commits from an IDE outside the shell work too; BUN is the bun
  # xtask's build.rs runs to generate its Skir types. The compiler comes from PATH, as in the shell: Cargo
  # takes a compiler named in RUSTC for another one, and then every commit would build xtask again and
  # replace the program under a check that runs.
  git-hooks.hooks =
    let
      toolchain = config.languages.rust.toolchainPackage;
      hook = pkgs.writeShellScript "typewriter-hook" ''
        export PATH="${toolchain}/bin:$PATH" BUN="${pkgs.bun}/bin/bun"
        exec cargo xtask hook "$@"
      '';
    in
    {
      commit-message = {
        enable = true;
        name = "commit message";
        entry = "${hook} commit-msg"; # the hook runner passes the message file
        stages = [ "commit-msg" ];
      };
      staged-files = {
        enable = true;
        name = "staged files";
        entry = "${hook} pre-commit";
        stages = [ "pre-commit" ];
        pass_filenames = false; # xtask reads the staged index itself
        always_run = true;
      };
    };

  # WORKAROUND: in a linked worktree, prek 0.6 installs hooks for that worktree alone by default, and refuses
  # because the main checkout already has them. devenv means every worktree to share the hooks. Remove this
  # once devenv's own install passes `--scope repo`.
  git-hooks.package =
    pkgs.writeShellScriptBin "prek" ''
      if [[ "''${1-}" == install ]]; then set -- "$@" --scope repo; fi
      exec ${pkgs.prek}/bin/prek "$@"
    ''
    // {
      inherit (pkgs.prek) pname version;
    };
}

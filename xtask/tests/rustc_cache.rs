//! Exercise the local Rust wrapper with a separate cache and server for each test.

use std::fs;
use std::os::unix::fs::{PermissionsExt, symlink};
use std::path::{Path, PathBuf};
use std::process::{Command, Output};

const WRAPPER: &str = "typewriter-rustc-cache";

/// Two checkouts can share the same Cargo home and cache.
struct Machine {
    root: PathBuf,
}

impl Machine {
    fn new(name: &str) -> Self {
        // Keep the path short enough for a Unix socket.
        let root = PathBuf::from(format!("/tmp/tw-rustc-{}-{name}", std::process::id()));
        fs::create_dir_all(root.join("cargo/registry/src/dependency")).unwrap();
        fs::write(
            root.join("cargo/registry/src/dependency/lib.rs"),
            "pub fn answer() -> u32 { 42 }\n",
        )
        .unwrap();
        Self { root }
    }

    fn dependency(&self) -> PathBuf {
        self.root.join("cargo/registry/src/dependency")
    }

    fn wrapper(&self) -> Command {
        let mut command = Command::new(WRAPPER);
        for (name, _) in std::env::vars_os() {
            let text = name.to_string_lossy();
            if text.starts_with("SCCACHE_") || text.starts_with("CARGO") {
                command.env_remove(&name);
            }
        }
        command
            .env("XDG_CACHE_HOME", self.root.join("cache"))
            .env("CARGO_HOME", self.root.join("cargo"));
        command
    }

    /// Use the same compiler inputs with a distinct output directory per checkout.
    fn compile(&self, checkout: &str, source: &Path) -> Vec<u8> {
        self.compile_with(checkout, source, &[])
    }

    fn compile_with(&self, checkout: &str, source: &Path, env: &[(&str, &Path)]) -> Vec<u8> {
        let checkout = self.root.join(checkout);
        let out = checkout.join("target/deps");
        fs::create_dir_all(&out).unwrap();
        let output = self
            .wrapper()
            .args(["rustc", "--crate-name", "dependency", "--edition=2024"])
            .args([
                "lib.rs",
                "--crate-type",
                "lib",
                "--emit=dep-info,metadata,link",
            ])
            .args(["-C", "metadata=1", "-C", "extra-filename=-1", "--out-dir"])
            .arg(&out)
            .current_dir(source)
            .env("CARGO_PKG_NAME", "dependency")
            .env("CARGO_INSTALL_ROOT", checkout.join("cargo-install"))
            .env("CARGO_TARGET_DIR", checkout.join("target"))
            .envs(env.iter().copied())
            .output()
            .unwrap_or_else(|error| panic!("cannot run {WRAPPER} of the devenv shell: {error}"));
        succeeded(&output);
        fs::read(out.join("libdependency-1.rlib")).unwrap()
    }

    /// Sum hits and misses across compiler categories.
    fn hits_and_misses(&self) -> (u64, u64) {
        let output = self
            .wrapper()
            .args(["--show-stats", "--stats-format=json"])
            .output()
            .unwrap();
        succeeded(&output);
        let stats: serde_json::Value = serde_json::from_slice(&output.stdout).unwrap();
        let count = |name: &str| {
            stats["stats"][name]["counts"]
                .as_object()
                .unwrap()
                .values()
                .map(|count| count.as_u64().unwrap())
                .sum()
        };
        (count("cache_hits"), count("cache_misses"))
    }
}

impl Drop for Machine {
    fn drop(&mut self) {
        let _ = self.wrapper().arg("--stop-server").output();
        let _ = fs::remove_dir_all(&self.root);
    }
}

fn succeeded(output: &Output) {
    assert!(
        output.status.success(),
        "{}{}",
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    );
}

#[test]
fn a_dependency_one_checkout_compiled_serves_every_other() {
    let machine = Machine::new("shared");
    let first = machine.compile("one", &machine.dependency());
    let second = machine.compile("two", &machine.dependency());

    assert_eq!(machine.hits_and_misses(), (1, 1));
    assert_eq!(first, second);
}

#[test]
fn a_symlinked_cargo_home_shares_dependencies() {
    let machine = Machine::new("linked");
    let home = machine.root.join("linked-cargo");
    symlink(machine.root.join("cargo"), &home).unwrap();
    let dependency = home.join("registry/src/dependency");
    let env = [("CARGO_HOME", home.as_path())];
    let first = machine.compile_with("one", &dependency, &env);
    let second = machine.compile_with("two", &dependency, &env);

    assert_eq!(machine.hits_and_misses(), (1, 1));
    assert_eq!(first, second);
}

/// Concurrent cold starts should send all eight requests to the same Linux server.
#[cfg(target_os = "linux")]
#[test]
fn compiles_that_start_at_once_share_one_server() {
    let machine = Machine::new("parallel");
    std::thread::scope(|scope| {
        for checkout in ["1", "2", "3", "4", "5", "6", "7", "8"] {
            let machine = &machine;
            scope.spawn(move || machine.compile(checkout, &machine.dependency()));
        }
    });

    let (hits, misses) = machine.hits_and_misses();
    assert_eq!(hits + misses, 8);
}

#[test]
fn a_changed_dependency_is_compiled_again() {
    let machine = Machine::new("changed");
    let first = machine.compile("one", &machine.dependency());
    fs::write(
        machine.dependency().join("lib.rs"),
        "pub fn answer() -> u32 { 43 }\n",
    )
    .unwrap();
    let second = machine.compile("two", &machine.dependency());

    assert_eq!(machine.hits_and_misses(), (0, 2));
    assert_ne!(first, second);
}

#[test]
fn a_checkouts_own_crates_stay_out_of_the_cache() {
    // A procedural macro may read files that rustc does not track.
    let machine = Machine::new("own");
    let own = machine.root.join("one/src");
    fs::create_dir_all(&own).unwrap();
    fs::write(own.join("lib.rs"), "pub fn own() {}\n").unwrap();
    machine.compile("one", &own);
    machine.compile("one", &own);

    assert_eq!(machine.hits_and_misses(), (0, 0));
}

#[test]
fn a_checkout_linked_below_cargo_home_stays_out_of_the_cache() {
    let machine = Machine::new("alias");
    let own = machine.root.join("one/src");
    fs::create_dir_all(&own).unwrap();
    fs::write(own.join("lib.rs"), "pub fn own() {}\n").unwrap();
    let home = fs::canonicalize(machine.root.join("cargo")).unwrap();
    let alias = home.join("checkout");
    symlink(&own, &alias).unwrap();
    let env = [("CARGO_HOME", home.as_path()), ("PWD", alias.as_path())];
    machine.compile_with("one", &alias, &env);

    assert_eq!(machine.hits_and_misses(), (0, 0));
}

#[test]
fn a_cache_that_cannot_start_costs_no_build() {
    let machine = Machine::new("broken");
    // Simulate an inaccessible cache directory.
    let cache = machine.root.join("cache/typewriter/sccache");
    fs::create_dir_all(&cache).unwrap();
    fs::set_permissions(&cache, fs::Permissions::from_mode(0o000)).unwrap();

    let built = machine.compile("one", &machine.dependency());
    // Restore access for cleanup.
    fs::set_permissions(&cache, fs::Permissions::from_mode(0o755)).unwrap();
    assert!(!built.is_empty());
}

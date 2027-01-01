//! Publishes backend images and releases their manifests through Flux. The local cluster
//! reads a working tree snapshot. CI reads a commit from GitHub.

use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::Write;
use std::num::NonZeroUsize;
use std::path::{Path, PathBuf};
use std::process::Stdio;

use anyhow::{Context as _, Result, bail, ensure};
use clap::ValueEnum;

use crate::cargo_build::{CargoBuild, Invocation, Outcome, Packages, metadata};
use crate::cluster::{CheckedOut, CiCluster, Flux};
use crate::digest::Environment;
use crate::lock::HeavyTurn;
use crate::{CommandExt, Context, Scratch, secrets};

/// Tools deploy runs, for the doctor.
pub const TOOLS: &[&str] = &["wash", "crane", "kubectl", "flux", "tar", "git"];

/// The database jobs run surrealkit from this image's binary (`deploy/base/start/job.yaml`). The
/// database suites run devenv's surrealkit (`nix/default.nix`), which stays at the same release.
const SURREALKIT_IMAGE: &str = "ghcr.io/surrealdb/surrealkit:0.6.3";
/// The base of the database jobs, which need `/bin/sh`. surrealkit is linked against glibc, and
/// its image is built on Debian 12; on a musl base such as Alpine it does not start, which the
/// shell reports as the file not being found.
const DATABASE_BASE_IMAGE: &str = "debian:12-slim";
/// surrealkit's own CA bundle, which the slim base does not have.
const SURREALKIT_CA_BUNDLE: &str = "etc/ssl/certs/ca-certificates.crt";
/// The tag the component overlays pull (`deploy/local/workloaddeployment-patch.yaml`).
const COMPONENT_TAG: &str = "latest";
/// The tag the database overlay pulls (`backend/database/deploy/local/start/kustomization.yaml`).
const DATABASE_TAG: &str = "dev";
/// The local k3d cluster's kubeconfig context.
const LOCAL_CONTEXT: &str = "k3d-seamlezz-local";
const LOCAL_MIRROR: &str = "http://localhost:30080/git/typewriter.git";
/// The kubectl arguments that restart every workload, so the runtime operator pulls the images
/// just pushed.
const RESTART_WORKLOADS: [&str; 4] = ["delete", "workloadreplicasets", "--all-namespaces", "--all"];
/// The kubectl arguments that remove the local cluster's finished schema sync.
const RESYNC_SCHEMA: [&str; 5] = [
    "delete",
    "job",
    "--namespace=typewriter",
    "--selector=typewriter.seamlezz.com/db-rollout-action=start",
    "--ignore-not-found",
];

/// A cluster this command may deploy to. Nothing else is reachable.
#[derive(Clone, Copy, ValueEnum)]
pub enum Cluster {
    /// The local k3d cluster on the main checkout's machine.
    Local,
    /// The full tier's throwaway cluster (`cargo xtask cluster ci`).
    Ci,
}

/// The platform images are pushed for: k3d nodes run the host's architecture.
fn platform() -> &'static str {
    if cfg!(target_arch = "aarch64") {
        "linux/arm64"
    } else {
        "linux/amd64"
    }
}

/// How pushes reach a cluster's registry.
struct Registry {
    host: String,
    user: String,
    password: String,
}

impl Registry {
    fn repository(&self) -> String {
        format!("{}/typewriter", self.host)
    }
}

/// A backend component: a workspace member whose library is only a cdylib, a wasm component the
/// runtime deploys or the component suite runs.
pub(crate) struct Component {
    pub(crate) package: String,
    /// Cargo's opaque id of its package, which the component suite's artifact manifest names.
    pub(crate) package_id: String,
    /// Its library target, which names its artifact.
    pub(crate) target: String,
    /// Its release `.wasm`: where Cargo writes it, from [`components`]; the copy the finished
    /// shared build keeps, from [`build_components`].
    pub(crate) artifact: PathBuf,
    /// Whether the runtime deploys it: it has a `deploy/` folder, the predicate the component
    /// catalog check uses.
    pub(crate) deployable: bool,
}

/// Pushes this commit's backend to `cluster`'s registry; the CI cluster is the one an earlier
/// `cargo xtask cluster ci` created.
pub fn deploy(ctx: &Context, cluster: Cluster) -> Result<()> {
    match cluster {
        Cluster::Local => {
            ensure_main_checkout(ctx)?;
            // HeavyTurn covers compilation only. Keep other local deploys away from
            // the shared latest/dev tags until this release has finished pulling them.
            let _deploy = lock_local_deploy(Path::new("/tmp/typewriter-local-deploy.lock"))?;
            let mirror = LocalMirror::prepare(ctx, LOCAL_MIRROR)?;
            publish(
                ctx,
                &Registry {
                    host: "oci.local.seamlezz.net".into(),
                    user: "gabber235".into(),
                    password: secrets::local_registry_password()?,
                },
            )?;
            release_local(ctx, mirror).context(
                "local images published but release incomplete; Flux may be suspended, rerun cargo xtask deploy local to finish",
            )
        }
        Cluster::Ci => {
            let commit = CheckedOut::read(ctx)?;
            deploy_ci(ctx, &CiCluster::open(ctx)?, &commit)
        }
    }
}

fn release_local(ctx: &Context, mirror: LocalMirror<'_>) -> Result<()> {
    const START: &str = "typewriter-db-start";
    const BACKEND: &str = "typewriter-backend";
    const COMPLETE: &str = "typewriter-db-complete";
    let flux = Flux {
        ctx,
        context: LOCAL_CONTEXT,
    };
    // Flux also watches main independently. Pause consumers before moving it so
    // the old completed Job cannot satisfy the new backend's schema dependency.
    // On failure leave later stages paused. The next deploy resumes them in order.
    flux.suspend(&[COMPLETE, BACKEND, START])?;
    let revision = mirror.push(ctx)?;
    flux.fetch(BACKEND, "main", &revision)?;
    flux.kubectl(&RESYNC_SCHEMA).run()?;
    flux.resume(&[START], &revision)?;
    flux.resume(&[BACKEND], &revision)?;
    flux.kubectl(&RESTART_WORKLOADS).run()?;
    flux.wait_for_components()?;
    flux.resume(&[COMPLETE], &revision)
}

/// Pushes the backend of `commit`, which is checked out, to `ci`'s registry and releases it to its
/// Typewriter tenant.
pub fn deploy_ci(ctx: &Context, ci: &CiCluster, commit: &CheckedOut) -> Result<()> {
    ensure_main_checkout(ctx)?;
    let registry = &ci.clients.registry;
    publish(
        ctx,
        &Registry {
            host: registry.host.clone(),
            user: registry.user.clone(),
            password: ci.registry_password(ctx)?,
        },
    )?;
    ci.kubectl(ctx, &RESTART_WORKLOADS).run()?;
    ci.release(ctx, commit)
}

/// Builds every deployable component and pushes it and the database image to `registry`; the
/// caller restarts the cluster's workloads so they pull them.
fn publish(ctx: &Context, registry: &Registry) -> Result<()> {
    let (components, _) = {
        let _lock = HeavyTurn::acquire("deploy")?;
        build_deployable(ctx)?
    };
    for (package, artifact) in &components {
        let reference = format!("{}/{package}:{COMPONENT_TAG}", registry.repository());
        // The wash fork reads registry credentials from flags only; the long form keeps the
        // password out of errors (`crate::display`), and `=` keeps a password that starts with
        // `-` from parsing as a flag.
        ctx.tool(
            ".",
            "wash",
            &[
                "oci",
                "push",
                "-u",
                &registry.user,
                &format!("--password={}", registry.password),
                &reference,
            ],
        )
        .arg(artifact)
        .run()
        .with_context(|| format!("cannot push {reference}"))?;
    }
    push_database_image(ctx, registry)
}

/// Agent worktrees never deploy; only the main checkout publishes to a cluster.
fn ensure_main_checkout(ctx: &Context) -> Result<()> {
    let git_dir = |flag: &str| -> Result<PathBuf> {
        let path = ctx
            .tool(".", "git", &["rev-parse", "--path-format=absolute", flag])
            .output_text()?;
        Ok(PathBuf::from(path.trim()))
    };
    ensure!(
        git_dir("--git-dir")? == git_dir("--git-common-dir")?,
        "deploy runs from the main checkout only, not from a worktree"
    );
    Ok(())
}

/// The target and profile every component is built for. Must match
/// `component_test_model::{COMPONENT_TARGET, COMPONENT_PROFILE}`, which the component suite checks
/// every run manifest against.
pub(crate) const COMPONENT_TARGET: &str = "wasm32-wasip2";
pub(crate) const COMPONENT_PROFILE: &str = "release";

/// Builds the release `.wasm` of every backend component in one shared build, running `jobs`
/// jobs at once when given, and returns them, each with the artifact the finished build keeps, and
/// whether the build was reused. The stack, `cargo xtask deploy` and the components check all
/// build here, so one stamp covers each artifact and none undoes another's (the job count is no
/// input). Diagnostics go to `log`, or to the terminal. The caller holds the heavy turn.
pub(crate) fn build_components(
    ctx: &Context,
    jobs: Option<NonZeroUsize>,
    log: Option<&File>,
) -> Result<(Vec<Component>, Outcome)> {
    let mut components = components(ctx)?;
    let mut packages: Vec<&str> = components
        .iter()
        .map(|component| component.package.as_str())
        .collect();
    packages.dedup();
    let invocation = Invocation {
        profile: Some(COMPONENT_PROFILE),
        target: Some(COMPONENT_TARGET),
        jobs,
        ..Invocation::new("backend/Cargo.toml", &packages)
    };
    let build = CargoBuild::in_workspace(ctx, "components", invocation, |_| {
        components
            .iter()
            .map(|component| component.artifact.clone())
            .collect()
    })?;
    let outcome = build.run(ctx, &Environment::process(), log)?;
    for component in &mut components {
        component.artifact = build.finished(ctx, &component.artifact)?;
    }
    Ok((components, outcome))
}

/// [`build_components`], returning the artifact of each deployable component by its package.
pub(crate) fn build_deployable(ctx: &Context) -> Result<(BTreeMap<String, PathBuf>, Outcome)> {
    let (components, outcome) = build_components(ctx, None, None)?;
    let artifacts: BTreeMap<String, PathBuf> = components
        .into_iter()
        .filter(|component| component.deployable)
        .map(|component| (component.package, component.artifact))
        .collect();
    if artifacts.is_empty() {
        bail!("no deployable components in backend");
    }
    Ok((artifacts, outcome))
}

/// Where the release build puts the `.wasm` of the package or lib target `name`, below the
/// backend's Cargo target directory `target`.
pub(crate) fn release_artifact(target: &Path, name: &str) -> PathBuf {
    target
        .join(COMPONENT_TARGET)
        .join(COMPONENT_PROFILE)
        .join(format!("{}.wasm", name.replace('-', "_")))
}

/// Every backend component, by package.
pub(crate) fn components(ctx: &Context) -> Result<Vec<Component>> {
    let metadata = metadata(ctx, "backend/Cargo.toml", Packages::Members)?;
    let mut components = Vec::new();
    for package in metadata.packages {
        let Some(library) = package
            .targets
            .iter()
            .find(|target| target.crate_types == ["cdylib"])
        else {
            continue;
        };
        let deployable = package
            .manifest_path
            .parent()
            .is_some_and(|dir| dir.join("deploy").is_dir());
        components.push(Component {
            artifact: release_artifact(&metadata.target_directory, &library.name),
            target: library.name.clone(),
            package: package.name,
            package_id: package.id,
            deployable,
        });
    }
    components.sort_by(|one, other| one.package.cmp(&other.package));
    Ok(components)
}

/// Every deployable backend component, by package.
pub(crate) fn deployable(ctx: &Context) -> Result<Vec<Component>> {
    let components: Vec<Component> = components(ctx)?
        .into_iter()
        .filter(|component| component.deployable)
        .collect();
    if components.is_empty() {
        bail!("no deployable components in backend");
    }
    Ok(components)
}

/// Debian, plus /usr/local/bin/surrealkit, its CA bundle and /workspace/backend/database, entrypoint surrealkit.
fn push_database_image(ctx: &Context, registry: &Registry) -> Result<()> {
    let image = format!("{}/database:{DATABASE_TAG}", registry.repository());
    let scratch = Scratch::new("database-image")?;
    let stage = |name: &str| -> Result<PathBuf> {
        let path = scratch.0.join(name);
        fs::create_dir_all(&path)?;
        Ok(path)
    };

    let surrealkit = stage("surrealkit")?;
    let exported = scratch.0.join("surrealkit-image.tar");
    ctx.tool(
        ".",
        "crane",
        &["export", "--platform", platform(), SURREALKIT_IMAGE],
    )
    .arg(&exported)
    .run()?;
    tar(ctx)
        .arg("-xf")
        .arg(&exported)
        .arg("-C")
        .arg(&surrealkit)
        .arg("usr/local/bin/surrealkit")
        .arg(SURREALKIT_CA_BUNDLE)
        .run()?;

    let schema = stage("schema/workspace/backend")?;
    ctx.tool("backend", "cp", &["-R", "database", "surrealkit.toml"])
        .arg(&schema)
        .run()?;

    let surrealkit_layer = scratch.0.join("surrealkit.tar");
    let schema_layer = scratch.0.join("schema.tar");
    tar(ctx)
        .arg("-cf")
        .arg(&surrealkit_layer)
        .arg("-C")
        .arg(&surrealkit)
        .arg("usr")
        .arg("etc")
        .run()?;
    tar(ctx)
        .arg("-cf")
        .arg(&schema_layer)
        .arg("-C")
        .arg(scratch.0.join("schema"))
        .arg("workspace")
        .run()?;

    let mut login = ctx
        .tool(
            ".",
            "crane",
            &[
                "auth",
                "login",
                &registry.host,
                "-u",
                &registry.user,
                "--password-stdin",
            ],
        )
        .stdin(Stdio::piped())
        .spawn()
        .context("cannot start crane")?;
    login
        .stdin
        .take()
        .expect("stdin is piped")
        .write_all(registry.password.as_bytes())?;
    ensure!(
        login.wait()?.success(),
        "crane cannot log in to {}",
        registry.host
    );

    ctx.tool(
        ".",
        "crane",
        &[
            "append",
            "--platform",
            platform(),
            "-b",
            DATABASE_BASE_IMAGE,
            "-t",
            &image,
            "-f",
        ],
    )
    .arg(&surrealkit_layer)
    .arg("-f")
    .arg(&schema_layer)
    .run()?;
    ctx.tool(
        ".",
        "crane",
        &[
            "mutate",
            &image,
            "--workdir",
            "/workspace/backend",
            "--entrypoint",
            "/usr/local/bin/surrealkit",
        ],
    )
    .run()
}

/// tar without macOS resource fork entries, which would land in the image as `._` files.
fn tar(ctx: &Context) -> std::process::Command {
    let mut tar = ctx.tool(".", "tar", &[]);
    tar.env("COPYFILE_DISABLE", "1");
    tar
}

/// A local deploy replaces the mirror's main with a parentless backend snapshot.
/// Check reachability before publishing mutable image tags and refuse to overwrite
/// another deploy that moved main while the images were building.
struct LocalMirror<'a> {
    url: &'a str,
    previous: Option<String>,
    tree: String,
}

fn lock_local_deploy(path: &Path) -> Result<File> {
    let file = File::options()
        .create(true)
        .truncate(false)
        .write(true)
        .open(path)?;
    ensure!(
        crate::lock::try_lock(&file, path)?,
        "another local deploy is in progress"
    );
    Ok(file)
}

fn mirror_git(ctx: &Context) -> std::process::Command {
    let mut git = ctx.tool(".", "git", &[]);
    git.env("GIT_HTTP_LOW_SPEED_LIMIT", "1")
        .env("GIT_HTTP_LOW_SPEED_TIME", "30")
        .env("GIT_TERMINAL_PROMPT", "0");
    git
}

impl<'a> LocalMirror<'a> {
    fn prepare(ctx: &Context, url: &'a str) -> Result<Self> {
        let listing = mirror_git(ctx)
            .args(["ls-remote", "--refs", url, "refs/heads/main"])
            .output_text()
            .with_context(|| format!("cannot reach local Typewriter mirror {url}"))?;
        Ok(Self {
            url,
            previous: listing.split_whitespace().next().map(str::to_owned),
            tree: backend_tree(ctx)?,
        })
    }

    fn push(self, ctx: &Context) -> Result<String> {
        ensure!(
            backend_tree(ctx)? == self.tree,
            "backend changed while publishing images; rerun deploy before restarting workloads"
        );
        let revision = ctx
            .tool(
                ".",
                "git",
                &[
                    "-c",
                    "user.name=xtask",
                    "-c",
                    "user.email=xtask@localhost",
                    "commit-tree",
                    &self.tree,
                    "-m",
                    "Local Typewriter backend",
                ],
            )
            .output_text()?;
        let revision = revision.trim();
        // An empty lease requires the branch still to be absent on the first push.
        let lease = match self.previous {
            Some(previous) => format!("--force-with-lease=refs/heads/main:{previous}"),
            None => "--force-with-lease=refs/heads/main:".to_owned(),
        };
        mirror_git(ctx)
            .args([
                "push",
                "--no-follow-tags",
                &lease,
                self.url,
                &format!("{revision}:refs/heads/main"),
            ])
            .run()
            .with_context(|| {
                format!(
                    "images published but cannot update {}; rerun deploy",
                    self.url
                )
            })?;
        Ok(revision.to_owned())
    }
}

/// Start from the checkout index so even tracked files now covered by ignore rules
/// stay tracked. Only the backend subtree becomes reachable from the mirror.
fn backend_tree(ctx: &Context) -> Result<String> {
    let scratch = Scratch::new("deploy-index")?;
    let index = scratch.0.join("index");
    let own = ctx
        .tool(
            ".",
            "git",
            &["rev-parse", "--path-format=absolute", "--git-path", "index"],
        )
        .output_text()?;
    fs::copy(own.trim(), &index)?;
    ctx.tool(".", "git", &["add", "--all", "--", "backend"])
        .env("GIT_INDEX_FILE", &index)
        .run()?;
    let tree = ctx
        .tool(".", "git", &["write-tree", "--prefix=backend/"])
        .env("GIT_INDEX_FILE", &index)
        .output_text()?;
    Ok(tree.trim().to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_support::{TempRoot, refusal};

    #[test]
    fn local_deploy_owns_the_mutable_image_tags_until_release() {
        let root = TempRoot::new();
        let path = root.path("local.lock");
        let deploy = lock_local_deploy(&path).unwrap();
        let error = refusal(lock_local_deploy(&path));
        assert!(error.contains("another local deploy"), "{error}");
        drop(deploy);
        lock_local_deploy(&path).unwrap();
    }

    #[test]
    fn local_deploy_refuses_an_unreachable_mirror_before_publication() {
        let root = TempRoot::new();
        let missing = root.path("missing.git");
        let error = refusal(LocalMirror::prepare(&root.ctx, missing.to_str().unwrap()));
        assert!(
            error.contains("cannot reach local Typewriter mirror"),
            "{error}"
        );
        assert!(!missing.exists());
    }

    #[test]
    fn local_mirror_replaces_main_with_the_backend_working_tree_without_staging_it() {
        let root = TempRoot::new();
        root.git(&["init", "-b", "work"]);
        let bare = TempRoot::new();
        bare.git(&["init", "--bare"]);
        root.write("outside", "private");
        root.write("backend/old", "obsolete");
        root.write("backend/job", "original");
        root.git(&["add", "outside", "backend"]);
        root.commit("original");
        let mirror = bare.path("");
        let mirror = mirror.to_str().unwrap();
        LocalMirror::prepare(&root.ctx, mirror)
            .unwrap()
            .push(&root.ctx)
            .unwrap();

        root.write("backend/job", "staged");
        root.git(&["add", "backend/job"]);
        let index = fs::read(root.path(".git/index")).unwrap();
        let refs = root.git(&["show-ref", "--head"]);
        let stale = LocalMirror::prepare(&root.ctx, mirror).unwrap();
        root.write("backend/job", "working");
        root.write("backend/base/nats-subscriptions.generated.yaml", "subjects");
        root.write(".gitignore", "backend/secret\n");
        root.write("backend/secret", "private");
        fs::remove_file(root.path("backend/old")).unwrap();

        let error = stale.push(&root.ctx).unwrap_err();
        assert!(error.to_string().contains("backend changed"), "{error}");
        assert_eq!(bare.git(&["show", "main:job"]), "original");

        let revision = LocalMirror::prepare(&root.ctx, mirror)
            .unwrap()
            .push(&root.ctx)
            .unwrap();
        assert_eq!(bare.git(&["rev-parse", "main"]).trim(), revision);
        assert_eq!(
            bare.git(&["ls-tree", "-r", "--name-only", "main"]),
            "base/nats-subscriptions.generated.yaml\njob\n"
        );
        assert_eq!(bare.git(&["show", "main:job"]), "working");
        assert_eq!(fs::read(root.path(".git/index")).unwrap(), index);
        assert_eq!(root.git(&["show-ref", "--head"]), refs);
    }

    #[test]
    fn every_member_whose_library_is_only_a_cdylib_is_a_component_and_one_with_a_deploy_folder_deploys()
     {
        let root = TempRoot::new();
        root.write(
            "backend/Cargo.toml",
            "[workspace]\nmembers = [\"echo\", \"service/registration\", \"utils\", \"model\"]\n\
             resolver = \"3\"\n",
        );
        for (dir, name, crate_types) in [
            ("echo", "component-test-echo", Some("[\"cdylib\"]")),
            (
                "service/registration",
                "service-registration",
                Some("[\"cdylib\"]"),
            ),
            ("utils", "wasmcloud-utils", Some("[\"cdylib\", \"rlib\"]")),
            ("model", "model", None),
        ] {
            let lib = crate_types.map_or(String::new(), |types| {
                format!("\n[lib]\ncrate-type = {types}\n")
            });
            root.write(
                &format!("backend/{dir}/Cargo.toml"),
                &format!(
                    "[package]\nname = \"{name}\"\nversion = \"0.1.0\"\nedition = \"2024\"\n{lib}"
                ),
            );
            root.write(&format!("backend/{dir}/src/lib.rs"), "");
        }
        root.write(
            "backend/service/registration/deploy/base/kustomization.yaml",
            "",
        );
        root.ctx
            .tool(
                ".",
                "cargo",
                &[
                    "generate-lockfile",
                    "--offline",
                    "--quiet",
                    "--manifest-path",
                    "backend/Cargo.toml",
                ],
            )
            .run()
            .unwrap();

        let found: Vec<(String, String, bool)> = components(&root.ctx)
            .unwrap()
            .into_iter()
            .map(|component| (component.package, component.target, component.deployable))
            .collect();
        assert_eq!(
            found,
            [
                (
                    "component-test-echo".to_owned(),
                    "component_test_echo".to_owned(),
                    false
                ),
                (
                    "service-registration".to_owned(),
                    "service_registration".to_owned(),
                    true
                ),
            ]
        );
    }
}

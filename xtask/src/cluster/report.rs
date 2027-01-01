//! What a cluster that did not come up may say in public: which step stopped, which parts are stuck and
//! the one word reasons Kubernetes gives for it.
//!
//! The messages, logs and Secrets of the cluster can hold a secret, and looking for secrets in them would
//! miss the ones nobody thought of. So nothing here has a field for them: whatever is not a [`Word`], a
//! [`Name`] or a number is never read.

use std::collections::BTreeMap;
use std::fmt;

use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};

use crate::{CommandExt as _, Context};

/// Where the run that made the cluster leaves its report, relative to the repository root.
pub const FILE: &str = ".xtask/cluster-report.json";

/// The tasks of the Infrastructure repository that `ci:up` runs, in order.
const STEPS: [&str; 4] = ["ci:create", "ci:secret-zero", "ci:flux", "ci:up"];

/// What has to become ready, and what its kind is called.
const KINDS: [(&str, &str); 7] = [
    // First, since the others wait for it.
    ("jobs.batch", JOB),
    ("gitrepositories.source.toolkit.fluxcd.io", "GitRepository"),
    (
        "kustomizations.kustomize.toolkit.fluxcd.io",
        "Kustomization",
    ),
    ("helmreleases.helm.toolkit.fluxcd.io", "HelmRelease"),
    ("terraforms.infra.contrib.fluxcd.io", "Terraform"),
    ("externalsecrets.external-secrets.io", "ExternalSecret"),
    (
        "workloaddeployments.runtime.wasmcloud.dev",
        "WorkloadDeployment",
    ),
];
const JOB: &str = "Job";

/// A broken cluster repeats itself, and the facts of every night are kept.
const MOST: usize = 40;

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Report {
    pub steps: Vec<Step>,
    pub objects: Vec<Object>,
    pub pods: Vec<Pod>,
    pub warnings: Vec<Warning>,
    /// The kinds the cluster could not list.
    pub unread: Vec<Word>,
    /// How much more there was than a report holds.
    pub left_out: usize,
}

/// One word of letters, such as `BackoffLimitExceeded`. Kubernetes calls for a reason like that, but
/// nothing stops a controller from writing something else there.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(try_from = "String", into = "String")]
pub struct Word(String);

impl Word {
    fn new(text: &str) -> Option<Self> {
        let plain =
            (1..=64).contains(&text.len()) && text.bytes().all(|it| it.is_ascii_alphabetic());
        plain.then(|| Self(text.to_owned()))
    }
}

/// The name of something in the cluster, with its namespace.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(try_from = "String", into = "String")]
pub struct Name(String);

impl Name {
    fn new(text: &str) -> Option<Self> {
        let plain = (1..=320).contains(&text.len())
            && text
                .bytes()
                .all(|it| it.is_ascii_lowercase() || it.is_ascii_digit() || b"-.:/".contains(&it));
        plain.then(|| Self(text.to_owned()))
    }
}

macro_rules! text {
    ($type:ident) => {
        impl TryFrom<String> for $type {
            type Error = &'static str;

            fn try_from(text: String) -> Result<Self, Self::Error> {
                Self::new(&text).ok_or("not plain enough to publish")
            }
        }

        impl From<$type> for String {
            fn from(text: $type) -> Self {
                text.0
            }
        }

        impl fmt::Display for $type {
            fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
                f.write_str(&self.0)
            }
        }
    };
}
text!(Word);
text!(Name);

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Step {
    pub name: Name,
    /// None for one that never ended.
    pub seconds: Option<u64>,
    pub passed: bool,
}

/// Something that is not ready.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Object {
    pub kind: Word,
    pub name: Name,
    pub conditions: Vec<Condition>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Condition {
    pub is: Word,
    pub status: Word,
    pub reason: Option<Word>,
}

/// A pod that is not ready, or that is but had to start again.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Pod {
    pub name: Name,
    pub phase: Option<Word>,
    pub containers: Vec<Container>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Container {
    pub name: Name,
    pub restarts: u32,
    /// Why it does not run now.
    pub waits: Option<Word>,
    /// How it ended, now or the last time.
    pub ended: Option<Ended>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Ended {
    pub reason: Option<Word>,
    pub exit_code: i32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Warning {
    pub kind: Word,
    pub name: Name,
    pub reason: Word,
    pub count: u32,
}

impl Report {
    /// Asks the cluster behind `kubectl`. What it cannot list is named and the rest still counts, since a
    /// broken cluster is what this reads.
    pub fn of(ctx: &Context, kubectl: impl Fn(&Context, &[&str]) -> std::process::Command) -> Self {
        Self::from_lists(|resource| {
            kubectl(
                ctx,
                &["get", resource, "-A", "-o", "json", "--request-timeout=30s"],
            )
            .output_text()
            .inspect_err(|error| eprintln!("{error:#}"))
            .ok()
        })
    }

    fn from_lists(list: impl Fn(&str) -> Option<String>) -> Self {
        let mut report = Self::default();
        for (resource, kind) in KINDS {
            match items::<Listed<ObjectStatus>>(list(resource)) {
                Some(found) => report
                    .objects
                    .extend(found.iter().filter_map(|it| it.stuck(kind))),
                None => report.unread.extend(Word::new(kind)),
            }
        }
        match items::<Listed<PodStatus>>(list("pods")) {
            Some(found) => report
                .pods
                .extend(found.iter().filter_map(Listed::troubled)),
            None => report.unread.extend(Word::new("Pod")),
        }
        match items::<Event>(list("events")) {
            Some(found) => report.warnings = warnings(found),
            None => report.unread.extend(Word::new("Event")),
        }
        report.left_out =
            cut(&mut report.objects) + cut(&mut report.pods) + cut(&mut report.warnings);
        report
    }

    /// The step that stopped it.
    pub fn stopped_in(&self) -> Option<&Name> {
        self.steps.iter().find(|it| !it.passed).map(|it| &it.name)
    }
}

/// Keeps the first [`MOST`] and says how many went.
fn cut<T>(found: &mut Vec<T>) -> usize {
    let more = found.len().saturating_sub(MOST);
    found.truncate(MOST);
    more
}

/// The tasks of the Infrastructure repository that `output` says ran, by the lines devenv prints around
/// each.
pub fn steps_in(output: &str) -> Vec<Step> {
    STEPS
        .iter()
        .filter_map(|name| {
            let says = |mark: &str| {
                let start = format!("{mark} Running {name}");
                output
                    .lines()
                    .filter_map(|line| line.trim().strip_prefix(&start).map(str::to_owned))
                    .find(|rest| rest.is_empty() || rest.starts_with(' '))
            };
            let (ended, passed) = match (says("✓"), says("✖")) {
                (Some(ended), _) => (Some(ended), true),
                (None, Some(ended)) => (Some(ended), false),
                (None, None) => {
                    says("•")?;
                    (None, false)
                }
            };
            Some(Step {
                name: Name::new(name)?,
                seconds: ended.as_deref().and_then(seconds),
                passed,
            })
        })
        .collect()
}

/// Reads ` in 2706s (failed)`, also with the other units devenv counts in.
fn seconds(ended: &str) -> Option<u64> {
    let time = ended.trim().strip_prefix("in ")?.split(' ').next()?;
    let unit = time.trim_start_matches(|it: char| it.is_ascii_digit() || it == '.');
    let count: f64 = time.strip_suffix(unit)?.parse().ok()?;
    match unit {
        "s" => Some(count.round() as u64),
        "ms" | "µs" | "ns" => Some(0),
        _ => None,
    }
}

fn items<T: DeserializeOwned>(json: Option<String>) -> Option<Vec<T>> {
    #[derive(Deserialize)]
    struct List<T> {
        items: Vec<T>,
    }
    serde_json::from_str::<List<T>>(&json?)
        .inspect_err(|error| eprintln!("cannot read a list of the cluster: {error}"))
        .ok()
        .map(|list| list.items)
}

#[derive(Deserialize)]
struct Listed<S> {
    metadata: Metadata,
    #[serde(default)]
    status: S,
}

#[derive(Default, Deserialize)]
struct Metadata {
    #[serde(default)]
    namespace: String,
    #[serde(default)]
    name: String,
}

impl Metadata {
    fn named(&self) -> Option<Name> {
        match self.namespace.as_str() {
            "" => Name::new(&self.name),
            namespace => Name::new(&format!("{namespace}/{}", self.name)),
        }
    }
}

#[derive(Default, Deserialize)]
struct ObjectStatus {
    #[serde(default)]
    conditions: Vec<RawCondition>,
}

#[derive(Deserialize)]
struct RawCondition {
    r#type: String,
    status: String,
    #[serde(default)]
    reason: String,
}

impl Listed<ObjectStatus> {
    /// None when it is ready. A Job that still runs has no condition at all.
    fn stuck(&self, kind: &str) -> Option<Object> {
        let wanted = if kind == JOB { "Complete" } else { "Ready" };
        let conditions = &self.status.conditions;
        if conditions
            .iter()
            .any(|it| it.r#type == wanted && it.status == "True")
        {
            return None;
        }
        Some(Object {
            kind: Word::new(kind)?,
            name: self.metadata.named()?,
            conditions: conditions
                .iter()
                .filter_map(|it| {
                    Some(Condition {
                        is: Word::new(&it.r#type)?,
                        status: Word::new(&it.status)?,
                        reason: Word::new(&it.reason),
                    })
                })
                .collect(),
        })
    }
}

#[derive(Default, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct PodStatus {
    phase: String,
    init_container_statuses: Vec<ContainerStatus>,
    container_statuses: Vec<ContainerStatus>,
}

#[derive(Default, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct ContainerStatus {
    name: String,
    ready: bool,
    restart_count: u32,
    state: State,
    last_state: State,
}

#[derive(Default, Deserialize)]
#[serde(default)]
struct State {
    waiting: Option<Waiting>,
    terminated: Option<Terminated>,
}

#[derive(Deserialize)]
struct Waiting {
    #[serde(default)]
    reason: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Terminated {
    #[serde(default)]
    reason: String,
    exit_code: i32,
}

impl Listed<PodStatus> {
    fn troubled(&self) -> Option<Pod> {
        let status = &self.status;
        let containers: Vec<Container> = status
            .init_container_statuses
            .iter()
            .chain(&status.container_statuses)
            .filter(|it| it.restart_count > 0 || (!it.ready && status.phase != "Succeeded"))
            .filter_map(|it| {
                let ended = it
                    .state
                    .terminated
                    .as_ref()
                    .or(it.last_state.terminated.as_ref());
                Some(Container {
                    name: Name::new(&it.name)?,
                    restarts: it.restart_count,
                    waits: it
                        .state
                        .waiting
                        .as_ref()
                        .and_then(|it| Word::new(&it.reason)),
                    ended: ended.map(|it| Ended {
                        reason: Word::new(&it.reason),
                        exit_code: it.exit_code,
                    }),
                })
            })
            .collect();
        let fine = matches!(status.phase.as_str(), "Running" | "Succeeded");
        (!fine || !containers.is_empty()).then_some(Pod {
            name: self.metadata.named()?,
            phase: Word::new(&status.phase),
            containers,
        })
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Event {
    #[serde(default)]
    r#type: String,
    #[serde(default)]
    reason: String,
    count: Option<u32>,
    involved_object: Involved,
}

#[derive(Deserialize)]
struct Involved {
    #[serde(default)]
    kind: String,
    #[serde(flatten)]
    metadata: Metadata,
}

/// The warnings among `events`, each once, the ones that came most often first.
fn warnings(events: Vec<Event>) -> Vec<Warning> {
    let mut counts: BTreeMap<(Word, Name, Word), u32> = BTreeMap::new();
    for event in events.into_iter().filter(|it| it.r#type == "Warning") {
        let about = &event.involved_object;
        if let (Some(kind), Some(name), Some(reason)) = (
            Word::new(&about.kind),
            about.metadata.named(),
            Word::new(&event.reason),
        ) {
            *counts.entry((kind, name, reason)).or_default() += event.count.unwrap_or(1);
        }
    }
    let mut warnings: Vec<Warning> = counts
        .into_iter()
        .map(|((kind, name, reason), count)| Warning {
            kind,
            name,
            reason,
            count,
        })
        .collect();
    warnings.sort_by_key(|it| std::cmp::Reverse(it.count));
    warnings
}

impl fmt::Display for Report {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        for Step {
            name,
            seconds,
            passed,
        } in &self.steps
        {
            let ended = if *passed { "passed" } else { "failed" };
            match seconds {
                Some(seconds) => writeln!(f, "{name} {ended} after {seconds} s")?,
                None => writeln!(f, "{name} never ended")?,
            }
        }
        for object in &self.objects {
            write!(f, "{} {}:", object.kind, object.name)?;
            if object.conditions.is_empty() {
                write!(f, " says nothing yet")?;
            }
            for Condition { is, status, reason } in &object.conditions {
                write!(f, " {is}={status}")?;
                if let Some(reason) = reason {
                    write!(f, " ({reason})")?;
                }
            }
            writeln!(f)?;
        }
        for pod in &self.pods {
            write!(f, "Pod {}:", pod.name)?;
            if let Some(phase) = &pod.phase {
                write!(f, " {phase}")?;
            }
            for container in &pod.containers {
                write!(f, ", {}", container.name)?;
                if let Some(waits) = &container.waits {
                    write!(f, " waits for {waits}")?;
                }
                if container.restarts > 0 {
                    write!(f, " restarted {} times", container.restarts)?;
                }
                if let Some(Ended { reason, exit_code }) = &container.ended {
                    write!(f, " ended with exit code {exit_code}")?;
                    if let Some(reason) = reason {
                        write!(f, " ({reason})")?;
                    }
                }
            }
            writeln!(f)?;
        }
        for warning in &self.warnings {
            writeln!(
                f,
                "{} times {} about {} {}",
                warning.count, warning.reason, warning.kind, warning.name
            )?;
        }
        for kind in &self.unread {
            writeln!(f, "the cluster could not list any {kind}")?;
        }
        if self.left_out > 0 {
            writeln!(f, "and {} more", self.left_out)?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    const SECRET: &str = "hunter2";

    /// A cluster as it stood on 2026-12-29, with a secret in every text it has.
    fn broken(resource: &str) -> Option<String> {
        let items = match resource {
            "kustomizations.kustomize.toolkit.fluxcd.io" => json!([
                {"metadata": {"namespace": "flux-system", "name": "platform"}, "status": {"conditions": [
                    {"type": "Ready", "status": "False", "reason": "HealthCheckFailed", "message": SECRET},
                    {"type": "Healthy", "status": "False", "reason": "password: hunter2", "message": SECRET},
                ]}},
                {"metadata": {"namespace": "flux-system", "name": "flux"}, "status": {"conditions": [
                    {"type": "Ready", "status": "True", "reason": "ReconciliationSucceeded", "message": SECRET},
                ]}},
            ]),
            "jobs.batch" => json!([
                {"metadata": {"namespace": "artifact-keeper", "name": "repositories",
                    "annotations": {"note": SECRET}}, "status": {"active": 1}},
                {"metadata": {"namespace": "artifact-keeper", "name": "done"}, "status": {"conditions": [
                    {"type": "Complete", "status": "True"},
                ]}},
            ]),
            "pods" => json!([
                {"metadata": {"namespace": "artifact-keeper", "name": "repositories-chfq4"},
                    "spec": {"containers": [{"env": [{"name": "PASSWORD", "value": SECRET}]}]},
                    "status": {"phase": "Running", "message": SECRET, "containerStatuses": [
                        {"name": "setup", "ready": true, "restartCount": 3, "state": {"running": {}},
                            "lastState": {"terminated": {"exitCode": 11, "reason": "Error", "message": SECRET}}},
                    ]}},
                {"metadata": {"namespace": "nats", "name": "nats-0"}, "status": {"phase": "Running",
                    "containerStatuses": [{"name": "nats", "ready": true, "restartCount": 0}]}},
                {"metadata": {"namespace": "openbao", "name": "openbao-0"}, "status": {"phase": "Pending",
                    "containerStatuses": [{"name": "openbao", "ready": false, "restartCount": 0,
                        "state": {"waiting": {"reason": "ImagePullBackOff", "message": SECRET}}}]}},
            ]),
            "events" => json!([
                {"type": "Warning", "reason": "Failed", "count": 2, "message": SECRET, "involvedObject":
                    {"kind": "Pod", "namespace": "artifact-keeper", "name": "repositories-chfq4"}},
                {"type": "Warning", "reason": "Failed", "message": SECRET, "involvedObject":
                    {"kind": "Pod", "namespace": "artifact-keeper", "name": "repositories-chfq4"}},
                {"type": "Normal", "reason": "Pulled", "message": SECRET, "involvedObject":
                    {"kind": "Pod", "namespace": "nats", "name": "nats-0"}},
            ]),
            "helmreleases.helm.toolkit.fluxcd.io" => return None,
            _ => json!([]),
        };
        Some(json!({ "items": items }).to_string())
    }

    #[test]
    fn a_broken_cluster_says_what_is_stuck_and_none_of_its_texts() {
        let report = Report::from_lists(broken);
        assert_eq!(
            report.to_string(),
            "Job artifact-keeper/repositories: says nothing yet\n\
             Kustomization flux-system/platform: Ready=False (HealthCheckFailed) Healthy=False\n\
             Pod artifact-keeper/repositories-chfq4: Running, setup restarted 3 times ended with \
             exit code 11 (Error)\n\
             Pod openbao/openbao-0: Pending, openbao waits for ImagePullBackOff\n\
             3 times Failed about Pod artifact-keeper/repositories-chfq4\n\
             the cluster could not list any HelmRelease\n"
        );
        let kept = serde_json::to_string(&report).unwrap();
        assert!(!kept.contains(SECRET), "{kept}");
        assert_eq!(serde_json::from_str::<Report>(&kept).unwrap(), report);
    }

    #[test]
    fn a_kept_report_with_anything_but_plain_words_is_refused() {
        let kept = json!({"steps": [], "objects": [], "pods": [], "unread": [], "left_out": 0,
            "warnings": [{"kind": "Pod", "name": "a/b", "reason": "token abc", "count": 1}]});
        assert!(serde_json::from_value::<Report>(kept).is_err());
    }

    #[test]
    fn a_report_that_is_cut_keeps_the_jobs_and_says_how_much_is_missing() {
        let stuck = |resource: &str| {
            let count = match resource {
                "jobs.batch" => 1,
                "helmreleases.helm.toolkit.fluxcd.io" => MOST,
                _ => 0,
            };
            let items: Vec<_> = (0..count)
                .map(|it| json!({"metadata": {"namespace": "a", "name": format!("b-{it}")}}))
                .collect();
            Some(json!({ "items": items }).to_string())
        };
        let report = Report::from_lists(stuck);
        assert_eq!(report.objects.len(), MOST);
        assert_eq!(report.objects[0].kind.to_string(), JOB);
        assert!(report.to_string().ends_with("\nand 1 more\n"), "{report}");
    }

    #[test]
    fn the_steps_are_read_from_what_devenv_prints() {
        let output = "• Running ci:create\n✓ Running ci:create in 22.7s\n\
                      ✓ Running ci:secret-zero in 645ms\n• Running ci:flux\n\
                      ✖ Running ci:flux in 2706s (failed)\n• Running ci:up\n• Running ci:upset\n";
        let report = Report {
            steps: steps_in(output),
            ..Report::default()
        };
        assert_eq!(
            report.to_string(),
            "ci:create passed after 23 s\nci:secret-zero passed after 0 s\n\
             ci:flux failed after 2706 s\nci:up never ended\n"
        );
        assert_eq!(report.stopped_in().unwrap().to_string(), "ci:flux");
        assert_eq!(steps_in("token abc\n"), []);
    }
}

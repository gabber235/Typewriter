use super::*;

fn turn(name: &str, tree: &str, arrival: u64, duration: u64) -> Turn {
    serde_json::from_value(serde_json::json!({
        "name": name, "worktree": tree, "queued_at_secs": arrival,
        "queued_millis": 0, "held_millis": duration * 1000, "passed": true, "parts": {}
    }))
    .unwrap()
}

#[test]
fn promotion_requires_prior_successes_and_a_bounded_history() {
    let mut history = Estimates::default();
    let mut job = turn("xtask:test", "one", 0, 10);
    for _ in 0..4 {
        history.learn(&job);
    }
    assert_eq!(history.short(&job.name), None);
    history.learn(&job);
    assert_eq!(history.short(&job.name), Some(10_000));
    job.held_millis = 300_000;
    history.learn(&job);
    assert_eq!(history.short(&job.name), None);
}

#[test]
fn a_pair_requires_separate_trees_and_does_not_trust_unknown_work() {
    let a = turn("services", "one", 0, 300);
    let mut b = turn("backend:test", "one", 0, 60);
    assert!(!pair(&a, &b));
    b.worktree = "two".into();
    assert!(pair(&a, &b));
    b.name = "heavy".into();
    assert!(!pair(&a, &b));
}

#[test]
fn pairing_staggers_and_charges_both_builds_for_the_overlap() {
    let jobs = [
        turn("services", "a", 0, 100),
        turn("backend:test", "b", 1, 50),
    ];
    let result = replay(&jobs, Policy::Pair, false);
    assert_eq!(result.finish, [115_000, 95_000]);
    assert_eq!(result.pairs, 1);
}

#[test]
fn linked_arrivals_preserve_measured_think_time() {
    let mut jobs = [
        turn("services", "a", 0, 100),
        turn("backend:test", "b", 1, 50),
        turn("xtask:test", "b", 155, 10),
    ];
    jobs[1].queued_millis = 99_000;
    assert_eq!(replay(&jobs, Policy::Pair, true).finish[2], 125_000);
    assert_eq!(replay(&jobs, Policy::Pair, false).finish[2], 165_000);
}

#[test]
fn short_work_can_pass_twice_then_the_oldest_gets_the_machine() {
    let mut jobs: Vec<_> = (0..5)
        .map(|i| turn("xtask:test", "a", i * 10, 10))
        .collect();
    jobs.push(turn("services", "b", 50, 100));
    jobs.push(turn("services", "c", 51, 300));
    jobs.extend((52..56).map(|a| turn("xtask:test", "a", a, 10)));
    let result = replay(&jobs, Policy::Short, false);
    assert_eq!(result.finish[6], 470_000);
    assert_eq!(result.finish[7], 160_000);
}

#[test]
fn opaque_commands_never_earn_priority_from_an_unrelated_command() {
    let mut history = Estimates::default();
    for _ in 0..10 {
        history.learn(&turn("heavy", "a", 0, 1));
    }
    assert_eq!(history.short("heavy"), None);
}

#[test]
fn whole_checks_keep_their_light_step_floor() {
    let check = Check {
        id: "id".into(),
        elapsed_ms: 100_000,
        heavy_ms: 60_000,
        light_ms: 100_000,
        passed: true,
        steps: vec!["xtask:test".into()],
    };
    assert_eq!(check.project(60_000, 20_000, (0, 0)), 100_000);
    assert_eq!(check.project(60_000, 120_000, (0, 0)), 120_000);
}

#[test]
fn report_requires_matching_complete_checks_and_uses_both_arrival_models() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("heavy.jsonl");
    let mut job = turn("xtask:test", "private-tree", now_secs() - 50, 10);
    job.run_id = Some("check-a".into());
    job.append(&path).unwrap();
    let checks = dir.path().join("checks.jsonl");
    let mut check = Check {
        id: "check-a".into(),
        elapsed_ms: 12_000,
        heavy_ms: 10_000,
        light_ms: 200,
        passed: true,
        steps: vec!["xtask:test".into(), "missing".into()],
    };
    fs::write(&checks, serde_json::to_string(&check).unwrap()).unwrap();
    assert!(analyze(&path).unwrap().contains("0 complete"));
    check.steps.pop();
    fs::write(
        &checks,
        format!("{}\n{{", serde_json::to_string(&check).unwrap()),
    )
    .unwrap();
    let report = analyze(&path).unwrap();
    assert!(report.contains("1 complete"));
    assert_eq!(report.matches("FIFO median 12000").count(), 2);
    assert!(report.contains("Keep FIFO"));
    assert!(!report.contains("private-tree"));
}

#[test]
fn a_new_candidate_needs_repeated_gains_without_tail_harm() {
    let mut jobs = Vec::new();
    let mut checks = Vec::new();
    for i in 0..15 {
        let start = 86_400 * (i / 5) + 300 * (i % 5);
        for (name, delay, duration, wait) in [("services", 0, 100, 0), ("backend:test", 1, 100, 99)]
        {
            let mut job = turn(name, name, start + delay, duration);
            job.queued_millis = wait * 1000;
            let id = format!("{i}-{name}");
            job.run_id = Some(id.clone());
            jobs.push(job);
            checks.push(Check {
                id,
                elapsed_ms: (duration + wait) * 1000,
                heavy_ms: (duration + wait) * 1000,
                light_ms: 0,
                passed: true,
                steps: vec![name.into()],
            });
        }
    }
    // A faster pair makes the first build slower. The median guard rejects it.
    assert!(compare(&jobs, &checks).contains("Keep FIFO"));
}

#[test]
fn three_days_of_faster_pairs_can_nominate_a_trial_without_granting_a_lock() {
    let mut jobs = Vec::new();
    let mut checks = Vec::new();
    for i in 0..30 {
        let start = 86_400 * (i / 10) + 400 * (i % 10);
        jobs.push(turn("services", "first", start, 150));
        let mut job = turn("backend:test", "second", start + 1, 60);
        job.queued_millis = 149_000;
        job.run_id = Some(i.to_string());
        jobs.push(job);
        checks.push(Check {
            id: i.to_string(),
            elapsed_ms: 209_000,
            heavy_ms: 209_000,
            light_ms: 0,
            passed: true,
            steps: vec!["backend:test".into()],
        });
    }
    assert!(compare(&jobs, &checks[..29]).contains("Keep FIFO"));
    assert!(compare(&jobs, &checks).contains("Candidate for controlled validation: Pair."));
}

#[test]
fn consecutive_work_in_a_check_cannot_run_before_its_earlier_step() {
    let mut jobs = [
        turn("services", "a", 0, 100),
        turn("heavy", "a", 1, 10),
        turn("backend:test", "a", 2, 30),
    ];
    for i in [0, 2] {
        jobs[i].run_id = Some("same".into());
    }
    let result = replay(&jobs, Policy::Fifo, false);
    assert_eq!(result.arrival[2], 100_000);
}

#[test]
fn generation_must_finish_before_parallel_checks_start() {
    let jobs = [turn("generate", "a", 0, 60), turn("services", "a", 60, 100)];
    let check = Check {
        id: "run".into(),
        elapsed_ms: 160_000,
        heavy_ms: 160_000,
        light_ms: 100_000,
        passed: true,
        steps: vec!["generate".into(), "services".into()],
    };
    let runs = [Sample {
        check: &check,
        indices: vec![0, 1],
    }];
    let mut times = replay(&jobs, Policy::Fifo, false);
    times.finish[1] = 100_000;
    assert_eq!(feedback(&jobs, &runs, &times), [160_000]);
    times.finish[0] = 20_000;
    assert_eq!(feedback(&jobs, &runs, &times), [120_000]);
}

#[test]
fn a_single_overtaking_step_can_exhaust_the_time_budget() {
    let mut jobs: Vec<_> = (0..5)
        .map(|i| turn("xtask:test", "a", i * 10, 10))
        .collect();
    jobs.push(turn("services", "b", 50, 100));
    jobs.push(turn("services", "c", 51, 300));
    jobs.push(turn("xtask:test", "a", 52, 115));
    jobs.push(turn("xtask:test", "a", 53, 10));
    let times = replay(&jobs, Policy::Short, false);
    assert_eq!(times.finish[6], 565_000);
}

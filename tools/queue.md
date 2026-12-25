# Verification queue experiments

Run `cargo xtask queue` to compare scheduling policies on this machine. It reads completed local work and runs simulations only. It never schedules a build, changes the live FIFO queue or contacts a server.

For a quick first pass, use `cargo xtask check --print` to preview a plan. When the uncommitted paths suggest a smaller check, the hint includes `quality`. Run the focused command while editing. If already queued, keep the ticket and use the hint next time. Before submission, cover all areas from `cargo xtask check --list --base <ref>` plus `quality`. A focused pass does not replace that coverage.

## What it records

Each local check appends its duration, result and heavy step names to `checks.jsonl` beside `heavy.jsonl` in `$XDG_STATE_HOME/typewriter` (default `~/.local/state/typewriter`). A process identifier and start timestamp join the records. The turn log contains worktree paths. Custom commands stay anonymous. Keep both files local.

A local check with heavy work refreshes `queue.txt` after releasing the build lock. A busy report writer skips that refresh. Run `cargo xtask queue` to recompute immediately. The replay reads at most the last 8 MiB and 4,096 records per log and considers turns queued within 14 days. The source logs remain append-only. A missing or unreadable history cannot change the exit status of a check.

Only complete matched checks count toward selection. Older turns still create contention and train estimates. Until complete checks appear, the report shows step timings for exploration. Times include queueing. Generation finishes first. Light steps then proceed in parallel, so speeding up a heavy step cannot remove the light work.

## How to read the comparison

- **Fixed** keeps independent submissions at their recorded times. Steps in the same check still follow each other.
- **Worktree-linked** also moves each tree's next submission with the preceding completion, keeping its observed idle gap. This approximates an agent waiting for feedback. Multiple independent agents in one tree can violate this assumption.
- **Short** allows a run with at most 60 seconds of estimated heavy work remaining to pass unknown or at least twice as long work. Estimates use the 75th percentile of the last 32 successful samples, with at least five samples and none over a minute. A run can be passed twice with a 120 second estimated budget. Each passing step reserves its own estimate and charges any overrun when it finishes. Subsequent steps rejoin the queue. An estimate cannot guarantee elapsed time.
- **Affinity** restricts those passes to the last worktree to finish. The replay holds recorded durations fixed. It cannot infer the cache savings of a different ordering.
- **Pair** models a second slot only across distinct worktrees, for services with services or selected backend and panel work. Starts are staggered by 30 seconds. Both jobs take 30% longer during overlap. **PairShort** also uses Short ordering. Neither simulation establishes safe memory use or build isolation.

The report rejects slower medians, worse p95 or any extra delay over two minutes against the same FIFO scenario. A candidate needs at least 30 complete heavy checks spanning three UTC days and a 5% median gain in both scenarios. The smallest sum of medians wins among eligible candidates. These are initial screening thresholds. Each refresh reconsiders every policy on the rolling window. A nomination calls for controlled validation. Live concurrency remains disabled.

Compare Gradle task counts and Cargo compile requests after a worktree switch with consecutive work in one tree. Cargo can serve a compile request from sccache. Differences in code, tools and workloads can explain the counts. Host memory, swap and stall samples include unrelated processes and detached daemons. Linux pressure figures are whole percentages of time all active tasks stalled over ten seconds. Missing measurements are unknown.

---
name: typewriter-dev-loop
description: Use while iterating on a Typewriter change, deciding what to verify next, or investigating a failed check or end-to-end run.
---

# Typewriter development loop

## Get an answer from the smallest useful check

Before you queue work, name the behaviour you expect to change and what would prove it. Start with a failing test at the lowest layer that can observe that behaviour. For a regression in one fixture, reproduce it there before running the whole suite.

After each edit, check only the areas it can affect, plus `quality`. Treat xtask’s suggestion as a starting point. It sees uncommitted paths and can miss dependencies or earlier commits. If the suggested check cannot catch the failure you are investigating, choose one that can.

## Spend a queue turn once

Look for an existing run of the same change before starting another. Decide whether to use [Boat](../../../tools/boat.md) before joining the local queue. Once queued, keep the ticket and use the wait to review the diff or inspect earlier results. Never cancel and resubmit for a better position or run the same check elsewhere.

A [queue simulation](../../../tools/queue.md) estimates what might have happened. It gives no permission to bypass the lock, overlap builds or skip coverage.

## Learn from a failure before retrying

Read the first failing case and its logs. Preserve the evidence you need before another run overwrites it. If a request was accepted, follow its trace to the effect the test expected.

Reproduce the conditions that matter. Keep the failing shard and seed when order could matter. If a case passes alone, restore its neighbours before calling it flaky. Change one condition at a time and explain what the next run will distinguish.

Let xtask own stack setup and teardown. Game tests need the stack environment. Never run the full deployment suite in an agent worktree.

## Finish with evidence

Compare the whole diff against the PR base. Match every affected area and `quality` to a passing result that still covers its inputs. Run any gaps together once the focused checks pass. After a fix, repeat only the affected checks.

Report what passed, what remains unverified and where to find the first failure. When reporting speed, include time spent waiting and rerunning. Keep local feedback time separate from time to green CI.

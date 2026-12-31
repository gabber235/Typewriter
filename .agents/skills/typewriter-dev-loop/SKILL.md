---
name: typewriter-dev-loop
description: Use while iterating on a Typewriter change, deciding what to verify next, or investigating a failed test, `ready` or journey.
---

# Typewriter development loop

## Ask the smallest question

Name the behaviour you expect to change and what would prove it. Write that test at the lowest layer that can see it, watch it fail, and run it with `cargo xtask test <file>` until it passes. Run `cargo xtask ready` when the change is complete, not after every edit.

Use the wait to review the diff. Never cancel and ask again for a better place in the line.

## Trust the short list

The short list is a few hundred tests that together reach most of the code. Here `ready` runs the core tests and those of the list that ran a line of the files you changed, by the last night. GitHub runs the whole list right after the merge, so a green `ready` is early confidence and not proof.

`ready` prints how many it chose. It names changed code without lines, which is new, only declares or is run by no test, and counts that through the rest of your change. Run a test yourself when such code is found without a reference, such as a generated registration. The whole list runs when nothing says what the change reaches, or when it touches a build file, an asset, the protocol, the toolchain or `harness/`.

`cargo xtask why <test>` says whether a test is on the list and by which rule. When your change needs a test that is not, run its file yourself.

Tests that touch your change and are not on the list run later, while the machine is free. The next command tells you when one of them broke because of the change.

## Learn from a failure before retrying

Read the first failing test and its log, which `ready` names. Earlier logs stay in `.xtask/logs/earlier/<step>/`.

Change one condition at a time, and know what the next run will tell apart. Keep the seed when a random search failed. When a test passes alone, run it with its neighbours before you call it unstable.

A test that is broken on `features/v1` too is not yours to fix or to skip. Tell the user.

## Report

Say what passed, what nobody has proven and where the first failure is. Give speed as time measured, with the wait in it.

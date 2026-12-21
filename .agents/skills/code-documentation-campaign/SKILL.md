---
name: code-documentation-campaign
description: Audit and improve Typewriter code documentation across current handwritten production code. Use for repository wide or domain scoped documentation work that must add missing context, repair stale claims, and improve weak existing docs without changing behavior.
---

# Code Documentation Campaign

Audit handwritten production code in the requested scope. Follow the root boundaries
and the `coding-principles` skill. Read the [quality standard](references/quality-standard.md)
and, for broad or parallel work, the [campaign procedure](references/campaign-procedure.md).

1. Inspect Git status and preserve unrelated edits. Run `scripts/audit_candidates.sh`
   from this skill with the repository root as its argument. Check the inventory against
   the requested scope. Record exclusions and reasons. Use tests as evidence unless
   explicitly asked to document them.
2. Trace each capability through owners, constructors, callers, state transitions,
   failures, tests and shared contracts. Verify claims against current code.
3. Repair stale comments first. Put context on the highest stable owner. Explain
   non-obvious public contracts and private decisions that span files. Remove repetition
   of names, signatures and implementation steps. Audit every file in scope even when
   it needs no edits.
4. Limit changes to comments and formatter whitespace in owned files. Get separate
   approval for executable changes. Run focused validation and root checks, inspect
   the diff for executable changes and run `git diff --check`.

Only the coordinator runs shared generation and snapshot validation after workers finish.
Do not commit unless asked.

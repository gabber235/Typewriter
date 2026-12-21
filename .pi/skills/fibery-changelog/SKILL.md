---
name: fibery-changelog
description: Generate Discord-ready changelogs from Fibery beta or milestone data. Use when the user asks for changelog, release notes, beta announcement, or /fibery-changelog.
metadata:
  short-description: Fibery to docs/changelog.md
---

# Fibery Changelog

1. Use the requested release type (`beta` or `full`). If missing, ask with `ask_user`.
2. Call `fibery_get_changelog_items` with `releaseType`. Descriptions default to enabled.
   If the release cannot be resolved, ask for a numeric `targetIdentifier` for a beta or
   a milestone `targetName` for a full release and retry.
3. Apply the [formatting and inclusion rules](references/formatting.md) for that release.
   Distill the user impact from descriptions and omit intake templates.
4. Write `docs/changelog.md` at the repository root and summarize inclusions and omissions.

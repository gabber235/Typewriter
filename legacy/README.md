# Legacy

The Typewriter 0.9 code, kept as a reference for converting features to v1. **Never edit it.** Nothing in
v1 builds, tests or imports it. Fixes to 0.9 go to the `develop` branch.

| Folder | What it was | Where v1 does it |
|---|---|---|
| `engine/` | Kotlin engine for Paper | `services/` |
| `extensions/` | Optional Kotlin modules | `services/extensions/` |
| `module-plugin/` | Gradle plugin that builds extensions | `services/imprint/` |
| `app/` | Flutter web panel | `panel/` |

`settings.toml` holds the version and Java release the old Gradle builds read.

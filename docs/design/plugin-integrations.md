# Plugin integrations

How an extension integrates with another Paper plugin (Vault, PlaceholderAPI, a test plugin) only
where that plugin is enabled. Decided 2026-11-22.

## Model

1. **Declare**: an extension declares each plugin once, with the API it compiles against. Source
   parts opt in.
2. **Compile**: only parts that use a plugin, and parts that include them, see its API.
3. **Check**: the Paper host reports its enabled plugins; a part that uses a missing plugin is
   ineligible for that engine, with a reason.
4. **Hook in**: a loaded runtime's classloader reaches the plugin's own classloader.
5. **Warn**: content that uses an entry whose behaviour no engine can run gets a finding.

## Declaration

```kotlin
typewriter {
    extension {
        val vault = plugin("Vault") {
            api("com.github.MilkBowl:VaultAPI:1.7.1") // any Gradle notation, also project(...)
            version("^1.7")                          // optional; any version without it
        }
        sourceSet("enginePaper") { engine(paper) }
        sourceSet("vault") { engine(paper); uses(vault) }
        sourceSet("vaultQuests") { engine(paper); uses(vault) }
    }
}
```

- The plugin name is the name Paper reports for it.
- `api(...)` goes on the compile only classpath of each part that uses the plugin, and of each part
  that includes such a part. No other part compiles against it.
- Repositories stay in the build's `repositories {}` block.
- The manifest records, per part, the plugins it needs (name and optional version range), including
  the ones it inherits through `includes`.
- The manifest records, per part, the entry types its handlers run, so the Realm can tell which
  part gives an entry its behaviour.

## Presence

- The Paper host reports its enabled plugins (name and version) in its presence answer
  (`RealmHostPresence.plugins`, from `HostPlugins`: Paper's `PaperHostPlugins`, none elsewhere). The
  loader starts on the first server tick, after every plugin is enabled. The Realm host polls
  presence, so an enable or disable reaches it within a poll.
- Versions parse leniently: the leading numeric version counts (`1.7.3-b131` is 1.7.3). A version
  without one fails only a part that declares a range.
- Eligibility has one home, the loader's deployment package (`Eligibility`, with a typed
  `IneligibleReason`), as it does for engines and capabilities. A part that needs a plugin the host
  does not report, or reports outside the declared range, is ineligible there with the reason
  "needs the Vault plugin" (or "needs Vault ^1.7, the engine has 1.6.0").
- A host's enabled plugins are part of its presence and of its projection basis, so a change in
  reported plugins projects that host again by the existing basis rule.

## Classloading

- When a part eligible on a runtime uses plugins, the loader puts a plugin bridge (`PluginBridge`)
  under that runtime's classloader: it resolves the engine classloader first, then the classloader
  of each plugin such a part uses, found through the host's plugins. Engine core is untouched. The
  compiler keeps the per part boundary; at runtime the boundary is the runtime.
- A plugin that is no longer enabled while a loaded part uses it refuses staging with a reason.
- Typewriter's own `paper-plugin.yml` lists no plugins. Any extension can integrate with any plugin.

## Checker

- An entry type lives in `common`; its behaviour may live in a part that uses a plugin.
- Engine coverage is computed by the loader at entry type level (`EngineCoverage`): each entry type
  no present engine runs, with what its handling parts need, from the target deployment's manifests
  and their handled entries, on every rollout pass.
- The Realm follows its host's coverage and installs it as the authoring view's coverage through an
  authoring view delta under the authoring admission, never through a store side path, exactly as a
  catalog change enters. Each entry type's coverage is a graph input that a check's evidence holds,
  so a commit reply judges a coverage finding against the coverage of its own revision.
- When content uses an entry whose behaviour runs on no engine of the Realm, the entry gets the
  `no_engine_runs` warning finding, for example "No engine runs Give money: it needs the Vault
  plugin."
- A warning blocks no publication; the plugin may arrive later. A coverage change refuses no save,
  so edits carry no coverage precondition.

## First user

The playtest bridge: a test only extension whose Paper part uses the `Playtest` plugin
(`api(project(":playtest-plugin"))`) for `AppliedPublications`, which sends each publication the
engine applies to the pool. The engine's work is counted by the test only `PlaytestTypewriter`
plugin, not the bridge. It has no wipe listener: an attempt settles only once its whole reaction ran, so nothing is left to drop at a wipe.
Game modules declare the bridge module, and the game stack alone installs it into its Realm.

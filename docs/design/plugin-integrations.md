# Plugin integrations

How an extension integrates with another Paper plugin (Vault, PlaceholderAPI, any other) only where that plugin is
enabled. Decided 2026-11-22; built in the plugin integrations slice of the event core.

## Model

1. **Declare**: an extension declares each plugin once, with the API it compiles against. Source parts opt in.
2. **Compile**: only parts that use a plugin, and parts that include them, see its API.
3. **Check**: the Paper host reports its enabled plugins; a part that uses a missing plugin is ineligible for that
   engine, with a reason.
4. **Hook in**: a loaded runtime's classloader reaches the plugin's own classloader.
5. **Warn**: content that uses an entry whose behaviour no engine can run gets a warning finding.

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
        sourceSet("vaultQuests") { engine(paper); includes("vault") }
    }
}
```

- The plugin name is the name Paper reports for it.
- `api(...)` goes on the compile only classpath of each part that uses the plugin, and of each part that includes such
  a part. No other part, common included, compiles against it, and no part bundles it.
- The extension's tests get every part with the engines, capabilities and implementation dependencies it declares, but no
  plugin API and nothing a part adds as compile only, such as Paper's API. The server provides those, and they may need
  a newer Java than the tests run on. A test that needs one declares it with `testImplementation`.
- Repositories stay in the build's `repositories {}` block.
- The manifest records, per part, the plugins it needs (name and optional version range), including the ones it
  inherits through `includes`. An extension gives each plugin one range.
- The manifest records, per part, the entry types its handlers run (`handledEntries`), so the Realm can tell which part
  gives an entry its behaviour. Code generation writes them per part: the triggered entry of a handler, its entry
  subscription, and the entry of each candidate it reads. The manifest task folds them in; the JAR never carries them.

## Presence

- The Paper host reports its enabled plugins (name and version) in its presence answer
  (`RealmHostPresence.plugins`, from `HostPlugins`: Paper's `PaperHostPlugins`, none elsewhere). The loader reads Paper's
  plugins at enable, on the server thread, and follows Paper's enable and disable events, so a plugin enabled after
  Typewriter reaches the next presence answer. Presence reads the snapshot and never asks Paper from another thread.
- Versions parse leniently: the leading numeric version counts (`1.7.3-b131` is 1.7.3, `v1.7` is 1.7.0). A version
  without one fails only a part that declares a range.
- Eligibility has one home, the loader's deployment package (`SourcePartEligibilityResolver`, with a typed
  `IneligibleReason`), as it does for engines and capabilities. A part that needs a plugin the host does not report, or
  reports outside the declared range, is ineligible there with the reason "needs the Vault plugin" (or "needs Vault
  ^1.7, the engine has 1.6.0").
- A host's enabled plugins are part of its presence and of its projection basis, so a change in reported plugins
  projects that host again by the existing basis rule. A change no part depends on projects the same content, which the
  host already runs, so nothing restages.
- The publication target ignores plugins: it stands for every primary engine, whatever each one has enabled.

## Classloading

- When a part eligible on a runtime uses plugins, the runtime's classloader bridges to them (`PluginBridge`): a class or
  resource resolves from the host API's classloader first, then from the runtime's own artifact, and only for one the
  artifact lacks, from the classloader of each plugin such a part uses, found through the host's plugins. The runtime's
  artifact comes before every plugin so that a library a plugin bundles never replaces the engine's own copy. This
  changes 597's order, which asked the plugins before the runtime's artifact. Engine core is untouched. The compiler
  keeps the per part boundary; at runtime the boundary is the runtime.
- A plugin that is no longer enabled while a loaded part uses it refuses staging with a reason naming the part and the
  plugin. The host's next presence answer projects it again without the part.
- Typewriter's own `paper-plugin.yml` lists no plugins. Any extension can integrate with any plugin.

## Checker

- An entry type lives in `common`; its behaviour may live in a part that uses a plugin. The same goes for what a formula reads: the `Live` type or the alias of a mirror stands in `common`, because the Realm checks formulas and never loads a part that needs a plugin, and only its writer stands in the part that uses the plugin ([live-data.md](live-data.md#generic-mirrors)).
- Engine coverage is computed by the loader at entry type level (`EngineCoverage`): each entry type no present engine
  runs, with what its handling parts need, from the target deployment's manifests and their handled entries, on every
  rollout pass. An entry type runs when any part that handles it runs on some engine of the Realm: the panel engine on
  the Realm's host, or a primary engine with the plugins its host reports. Only hosts the target admits count; a host
  whose API cannot run the target runs none of it. An engine that fails a part's engine or capability requirement is no
  reason while another engine meets it. An entry type no part handles is pure data and is never named.
- The Realm's host hands coverage to the Realm (`HostedRuntimeHost.engineCoverage`). The Realm installs it as the
  authoring view's coverage through an authoring view delta under the authoring admission, never through a store side
  path, exactly as a catalog change enters. Each entry type's coverage is a graph input that a check's evidence holds
  (`CheckEvidence.coverage`), so a commit reply judges a coverage finding against the coverage of its own revision, and
  a coverage change reruns only the checks of resources of the entry types it changed.
- When content uses an entry whose behaviour runs on no engine of the Realm, the entry gets the `no_engine_runs`
  warning finding, for example "No engine runs Give money: it needs the Vault plugin."
- Content findings carry a severity. A warning blocks no publication; the plugin may arrive later. A coverage change
  refuses no save, so edits carry no coverage precondition.

## Proof and first user

The model is proven at the unit and Realm layers: eligibility, the plugin bridge, the plugin snapshot's bookkeeping,
coverage per entry type, the rollout's plugin aware projections and coverage, the manifest's plugins and handled
entries, and the `no_engine_runs` warning once coverage enters through admission. The game suite loads one part that
uses a plugin, the game test bridge, but no game check turns a plugin on or off, and no automated check yet covers the wiring between them: Paper's enable and disable events, the host's presence answer and
runtime loader, and the Realm following its host's coverage.

The game test bridge is the only extension in the repository that uses a plugin: its Paper part declares the Playtest plugin with `uses(playtest)`. The Playtest plugin and pool stay free of Typewriter code. The first real user is an
extension that integrates with a plugin such as Vault.

## Open

- During an outage of every engine of a kind, each entry type handled only by parts of that kind warns, since coverage
  follows present hosts. Whether coverage should follow assigned hosts instead is open. Engine facts
  (panel-engine-communication, 10a and 10c) settle the same question for facts an engine reports: stored per engine,
  kept while it is offline, with a warning before any engine reported and an error after. Those reports are
  built (`ServerReport`). Whether coverage moves onto them is open.
- Coverage matches an entry type by its exact id. A handler on a supertype of entries (a `Triggered<T>` whose bound is
  a shared interface) names that supertype, which no resource's type matches, so such entries never warn.
- An entry type is covered when any handling part runs. Parts that are alternatives (Vault or another economy) and
  parts that each add behaviour (a common handler beside a Vault handler) read the same; telling them apart is open.

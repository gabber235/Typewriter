# Engines

How Typewriter values cross into an engine's own types and back. Engine kinds (Paper, the panel engine, future engines) are described in [live-data.md](live-data.md).

## Bridges

Every Typewriter value type that an engine uses natively needs a conversion in both directions: `Location` to Paper's `Location`, `MinecraftItem` to `ItemStack`, `Sound` to Adventure's `Sound`. The general bridge below is a sketch that was not built. Node 10 (#684) converts with plain functions in the Paper engine, such as `RichText.toComponent()`, and an extension adds its own items and components with one `ItemAdapters` part. Do not plan on `Bridge`, `toPlatform` or `fromPlatform`.

```kotlin
interface Bridge<T : Any, P : Any> {
    fun toPlatform(value: T): P
    fun fromPlatform(platform: P): T? // null: this bridge does not claim the value
}
```

```kotlin
// Paper engine, Minecraft capability
object LocationBridge : Bridge<Location, org.bukkit.Location> { ... }
object MinecraftItemBridge : Bridge<MinecraftItem, ItemStack> { ... } // fallback: claims every stack

// Nexo extension
object NexoItemBridge : Bridge<NexoItem, ItemStack> {
    override fun toPlatform(value: NexoItem) =
        NexoItems.itemFromId(value.id.key)!!.build().asQuantity(value.amount)
    override fun fromPlatform(platform: ItemStack) =
        NexoItems.idFromItem(platform)?.let { NexoItem(NexoItemId(it), platform.amount) }
}
```

Using a bridge:

```kotlin
player.inventory.addItem(reward.toPlatform()) // the bridge is picked by the value's type
val item: Item = stack.fromPlatform()         // specific bridges first, the fallback last
```

- The full path of a value is: stored data, decoded natively into a Kotlin value (`CompiledContent`), bridged into the engine's value.
- Reading back asks every bridge registered for that platform type whose Typewriter type fits the wanted type: specific bridges first (Nexo), then the fallback (Minecraft). So `fromPlatform<Position>()` and `fromPlatform<Location>()` read the same Paper `Location` through different bridges. This lookup is why bridges are registered objects, not plain extension functions. For items this order does not hold: copying a stack always gives a `MinecraftItem`, since only that keeps everything the stack holds. A formula that inspects a stack can read both that and the item a plugin recognises.
- KSP registers bridges per engine kind, like capabilities. A future engine supplies its own bridges for the same Typewriter types, so content never changes.
- `toPlatform` on a value the engine cannot provide (an unknown Nexo id) is a typed failure; publication checks catch it earlier, since each server reports what it has ([node-10.md](node-10.md#server-knowledge)).

## Version layers

Extensions and most engine code never mention a Minecraft version (decided 2026-11-05). Code is written once. Today it is compiled against the newest Paper (26.3), and one build runs on every release from 1.21.4. `cargo xtask e2e oldest-paper` checks the oldest one. The version layers below are designed and not built. A newer layer holds only what really changed.

```kotlin
typewriter {
    extension {
        // Runs on every supported release. Most extensions stop here.
        sourceSet("enginePaper") { engine(project(":engine-paper"), version = "^1") }

        // Optional, only to use something newer.
        sourceSet("paperSince26_2") {
            engine(project(":engine-paper"), version = "^1")
            since("26.2")
            includes("enginePaper")
        }
    }
}
```

- A server loads every layer up to its version, oldest first, so servers on different versions share one deployment.
- `since` is the only version word. There are no exact versions or upper limits, so nobody lists releases.
- For a bridge or a capability of the same type, the newest layer wins. A handler only adds; a layer cannot replace it.
- A release newer than any layer loads them all. A failing bridge is a typed failure for that one component.
- A server older than 1.21.4 fits no base layer, so the loader reports it and does not start the engine.
- The build also compiles each extension against the newest Paper, so a method that is gone is a build error and not a crash. From 1.21.4 to 26.2, 219 of the 19,783 members in `org.bukkit` are gone or changed by signature: 0 of 90 in `ItemStack`, 2 of 297 in `Player`.
- Version dependent features stay [capabilities](../vision/engines.md) to the code that uses them; a layer is how an engine provides one.

Not proven: the loader only adds parts today, so "newest wins" is new; a part per layer with its own Paper on the classpath, and KSP on it, are untried; a method that keeps its signature but acts differently is not caught.

## Wiring inside an engine

Engine internals are plain classes wired with Koin (decided 2026-11-03). Each engine deployment has one isolated `koinApplication`, closed with its runtime; `startKoin` is never used, because a global Koin would keep old engine classes alive after a reload and two engines in one test process would share it. Each engine kind brings its own module and hands it over through its own runtime entrypoint, with no provider discovery (node 3, 2026-11-21). Engine core offers the deployment's `CoroutineScope` as a single: a part of the engine kind that runs work of its own launches it there, on the engine's dispatcher, and the work ends with the deployment; an engine kind never builds a scope or dispatcher of its own (decided 2026-11-25):

```kotlin
@ImprintRuntimeEntrypoint
class PaperEngineEntrypoint : HostedRuntimeEntrypoint by EngineDeployment(paperModule)
```

Paper engine code loads outside Paper's plugin system, so one line in the Paper module brings in the plugin object, and every class needing it receives it through its constructor:

```kotlin
val paperModule = module {
    single<Plugin> { JavaPlugin.getPlugin(TypewriterLoaderPlugin::class.java) }
    single { SessionListener(get()) } binds arrayOf(OnlineSessions::class, RuntimeRegistrar::class)
    single { PaperEvents(get()) } onClose { it?.close() }
    single { PaperTickEnds(get()) } bind TickEnds::class
}
```

The session listener is the engine's `OnlineSessions`: it keeps the online players as a set on the main thread, each with the player's own login instant, also for the players already online when it starts, and the engine writes the keys off the game thread, so the tick never waits on NATS. A player who joins is claimed; a player who quits leaves the session vacant: alive for the vacancy so a server move or a rejoin takes it over, but held by nobody. An engine reload without a Paper restart unregisters the listener and leaves the keys alone; the new engine starts its set from the online players and takes their keys over, so sessions survive an engine upgrade.

## Engine communication

- Engine reports are ordinary typed values keyed by the `Engine` identity ([panel-engine-communication.md](panel-engine-communication.md) question 10): what an engine knows (worlds, registries, external plugin ids) is `Stored`, so search and checks read the last known value while the engine is offline; how far it is with the publication (`ContentReport`: idle, waiting, active or failed) stands in its producer row of the [observations bucket](live-data.md#demand-across-engines), so the publication view shows "applied on N of M engines". A published action checks the intended target’s active revision at execution. Draft edits can proceed during a publication failure.
- Panel emits use the [gateway](live-data.md#routes). A teleport targets the chosen Minecraft session once. Continuous updates such as a timeline playhead use a watch instead of repeated action results.
- An engine can write authored state directly through `RealmAuthoring`, so in game tools and recording will work without a panel (not built). Filling a field from the panel goes back through the panel engine, and the realm saves it as an edit of that user ([capture.md](capture.md)).
- A panel user chooses a target player (any online player), remembered per user in the realm (`ChosenTarget`); no account link is needed. In game tools are gated by a server permission and history records the Minecraft player as `initiated_by`. Linking Minecraft accounts to a Typewriter user is beta, for presence and per user team permissions in game.
- One host can run the realm, the Paper engine, and the panel engine together (exists: standalone runs every role).
- The panel engine holds the tab sessions. A user grant covers that user’s tabs. A [registered view](panel-engine-communication.md#two-way-editing) further scopes navigation and focus to the pane that is following the tool. A restart restores state by reading it again.
- Panel sessions reuse the existing presence heartbeat (`skir-src/organization/v1/presence.skir`: `PanelPresence{session_id, sequence, location}` on `presence.organization.{organization}.user.{user}`, route `organization_presence`). The panel engine consumes it to keep its set of sessions; there is no second heartbeat. `organization_presence` has `realm_participant` as a subscriber, through a subject family for events from a panel role to a service role (`subject.ts`). for events from a panel role to a service role (`subject.ts`). A panel engine's set has only tabs whose `PresenceLocation` is in its own realm, so a tab on the members page has no session. A heartbeat moves the tab's deadline to 45 seconds after it; the key is refreshed on the lease's own timer every 15 seconds with a 45 second TTL while the tab is in the set. `PresenceLeft`, leaving the realm, or a deadline that passes without a heartbeat removes the tab from the set, which leaves the key vacant with the 45 second vacancy, so a reload continues. The `Protagonist` comes from the permission bound `{user}` subject token, never from the payload.
- A panel request is one event delivered to the engine where its subject is live (hybrid routing); this does not contradict "interactions do not span engines".
- Same host shortcut (beta, decided 2026-11-04): engines and a realm on one host talk through the host locally instead of over NATS, for most traffic including stored data sync; engines and the realm do not notice. Contracts never assume NATS, and the host binds caller identity the way caller bound subjects do.
- Registry search and existence checks (materials, particles, worlds, a Nexo id) read the stored report of each server (`ServerReport`, such as `RegistryReport` and `WorldReport`), so they work while engines are offline. Actions (capture, teleport) are events to the engine where the subject is live, not a channel through the realm.

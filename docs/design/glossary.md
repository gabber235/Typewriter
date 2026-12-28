# Glossary

Every type, annotation, and term used in the design set, one line each, with the file that explains it. The primitives on one page are in [overview.md](overview.md).

An entry here does not mean that it is built. The state is in [build-graph.md](build-graph.md). Dialogues, waits, scenes and playing together are being designed again as a whole, and holds have their own topic, so do not build from those entries.

## Symbols

**`@As` and `@From`**: typed roles; an event marks two fields of one kind with `@As(Role::class)` and a handler picks one with `@From(Role::class)`. See [events-and-handlers.md](events-and-handlers.md#resolution).

**`@Rule`** marks a function whose receiver identifies its cause. An occurrence runs a handler. A maintained rule tracks its inputs and its result policy owns the answer. See [events and handlers](events-and-handlers.md#handler).

**`@Key`**: marks the fields of a Kotlin `Stored`, `Live`, or `Hold` type that are its keys; KSP turns a stored type into a `stored(...)` call. See [stored-data.md](stored-data.md#kotlin-form).

**`@TypewriterType`**: the v1 type annotation; on a developer defined stored type it carries an id and a revision so the migrator can convert its data, and every event carries it, so an event crosses engines as its catalog value. See [migrations.md](migrations.md#developer-migrator) and [events-and-handlers.md](events-and-handlers.md#event).

**`ArgumentEntry<T>`**: the one generic content command argument, with `T` picked and optional `choices`; its value reaches formulas as `name.value`. See [commands.md](commands.md#end-to-end-in-content).

**`CommandArgument<T>`**: object that makes a type usable as a command argument, found by supertype. See [commands.md](commands.md#end-to-end-in-content).

**`CommandContribution`**: parent of the holds that add `nodes` to a holder's command tree. See [commands.md](commands.md).

**`CommandTree`**: the engine's shared command tree, where each node checks whether this player has it now. See [commands.md](commands.md).

**`HasCommands`**: live trait that sends a connection its command tree. See [commands.md](commands.md).

**`/tw fire`**: the command that fires an entry for a target, written target first (`/tw fire <player> <entry>`) so suggestions follow the target. See [commands.md](commands.md#end-to-end-in-content).

## A

**Accessor (generated)**: the typed reader KSP generates for every field of every record type, on `RecordScope<ThatRecord>`; a `Var<T, C>` field reads as a plain `T`, at any depth, with context filled from the scope (decided 2026-11-23). A field named like a member of any scope KSP generates for the record (its `RecordScope`, its presentation scope, an entry's scopes) is a build error. See [events-and-handlers.md](events-and-handlers.md#reading-entry-values).

**`ActionBarSent`**: event for an action bar packet the server sends to a player, with the player and the message. See [packets.md](packets.md#1-a-typed-event-with-no-paper-in-it).

**`ActionBarSource`**: source that turns outgoing action bar packets into `ActionBarSent` through the wire. See [packets.md](packets.md#2-a-source-the-same-shape-as-a-paper-event-source).

**Action entry** (`ActionEntry`): the normal entry in a chain, which does something, makes its changes and goes on through its links. It is `Triggerable`, `Linking` and `Changing` together. See [events-and-handlers.md](events-and-handlers.md#starts-and-what-can-be-linked-to).

**`Added<T>`**: lifecycle event fired when a stored value, hold, or mirror appears for a set of keys. See [stored-data.md](stored-data.md#lifecycle-events).

**Adoption**: a hold of the same type and keys within the grace takes over the old hold and its snapshot, so neither `Removed` nor `Added` fires. See [interactions.md](interactions.md#grace-and-adoption).

**After phase**: the phase of handlers returning `Unit`, a `Live` type, or a `Runtime` type; they run after the outcome was applied and may suspend. See [events-and-handlers.md](events-and-handlers.md#return-value-decides-the-phase).

**`.all`**: lists every stored row of a variable, or every live value of a type, each with its keys. See [stored-data.md](stored-data.md#who-is-in-it).

**`All<T>`**: handler parameter that resolves to every value of type `T`. See [events-and-handlers.md](events-and-handlers.md#parameters).

**`Animating`**: dialogue `Live` value that exists only while a view animates, so the every tick draw has nothing to run otherwise. See [dialogue.md](dialogue.md#3-the-dialogue-package).

**`ArmSwing`**: example event with one meaning reached through several sources; the first source starts the occurrence and the others join it. See [events-and-handlers.md](events-and-handlers.md#event).

**`attempt()`**: runs a transaction function or `Changes` field. It waits only when the write is guarded and returns `Committed` or `Refused(message)`. `ensure()` always waits. See [stored-data.md](stored-data.md#transaction-functions).

**Audience**: an `AudienceEntry` tree whose criteria are formulas over mirrors and whose membership is the `InAudience` mirror. See [live-data.md](live-data.md#audiences).

**`AudienceContext`**: what an audience criterion sees: the protagonist, the engine, and `considered`, who can take a place. See [live-data.md](live-data.md#audiences).

**`AudienceMember`**: one protagonist in an audience, with when they entered and whether they are on this engine. See [live-data.md](live-data.md#audiences).

**`AuthoringCatalog`**: designed for a client that knows only the catalog, not built. The checked catalog of one generation, resolving types, schemas, and concrete forms. V1 has `ClientCatalog`, which the shared planner uses. See [authoring-writes.md](authoring-writes.md#kotlin-api).

**`AuthoringCommit`**: one record of the realm commit history: id, position, actor, time, and a `SavedChange` (the place, with before and after) per change; it stores attribution and drives undo. See [panel-engine-communication.md](panel-engine-communication.md) question 12.

**`AuthoringTransaction`**: the `EditContext` of an authored write block, adding untyped reads and writes by path that are checked before commit. See [authoring-writes.md](authoring-writes.md#kotlin-api).

## B

**`Because`**: field on every `Added` and `Removed` saying whether the value really changed (`Value`) or tracking started or stopped (`Tracking`). See [live-data.md](live-data.md#added-changed-removed-and-because).

**`BezierCameraSegment`**: camera segment shaped like a Blender curve, whose points carry handles that set direction and flow. See [scenes.md](scenes.md#3-camera-kinds).

**`BezierPoint`**: point of a Bezier camera segment: a position, an outgoing handle, an optional incoming handle, and an `Ease` toward the next point. See [scenes.md](scenes.md#3-camera-kinds).

**`bind`**: `Dynamics` registration that derives a generic type parameter of a resource type from that resource's content, through the generated handle `XBind.T`; a bound parameter needs no picker and is never stored. See [formula-language.md](formula-language.md#bind).

**Book**: a `Resource` (not an entry) that carries variables, instances, and imports. See [formula-language.md](formula-language.md#book).

**Build graph**: the graph of nodes (layers and the parts split from them) with their needs, which decides what can be built side by side. See [build-graph.md](build-graph.md).

**`BookContext`**: formula context of a book's `condition`: `protagonist` and `engine`, with book variables through scope. See [book-composition.md](book-composition.md#1-the-books).

**`BookGone`**: `Live` value keyed by step that appears when a running step's book, or the book its interaction started in, stops applying; its handler stops that part at once. See [book-composition.md](book-composition.md#7-stopping).

**`BookInlet`**: authored relay where a link comes into a book; its `through` links name the entries inside; publish removes it and rewires the links. See [book-composition.md](book-composition.md#2-inlets-and-outlets).

**Book instance**: one entry in a book's `instances` map, or a `New` embed of the book; publishing makes a thin copy of the book's resources for it, identified by source plus instance path. See [formula-language.md](formula-language.md#copies-at-publish).

**Book narrowing**: the check that only follows a link into a book that applies to the protagonist that link fills in. See [book-composition.md](book-composition.md#6-conditions).

**`BookOutlet`**: authored relay where a link leaves a book; entries inside link into it and an embed's `outlets` field links out of it; publish removes it. See [book-composition.md](book-composition.md#2-inlets-and-outlets).

**`BookVariable`**: a book variable's type and optional default. See [formula-language.md](formula-language.md#variables).

**`BookConfigurationProvider`**: the field rules of a book (`BookDefinition.rules`), where the key rules of its `variables` will go. See [formula-language.md](formula-language.md#variables).

**`BoundPath<T>`**: a place in authored content, such as where a capture or mode writes; its portable form is the `value_location` representation, so stored values can keep it, and it is an identity that ends when the place is gone. See [panel-engine-communication.md](panel-engine-communication.md#two-way-editing).

**Bridge**: a sketch that was not built, for converting a Typewriter value to and from an engine's own type. V1 uses plain functions in the Paper engine and `ItemAdapters`. See [engines.md](engines.md#bridges).

## C

**Calendar Event**: event entry that runs on a published recurrence, once for shared content. See [stored-data.md](stored-data.md#running-on-a-schedule).

**`CameraAim`**: where a camera segment looks, apart from where it goes: `Keyframes`, `Ahead`, or `At(target)`. See [scenes.md](scenes.md#3-camera-kinds).

**`CameraHold`**: the hold a camera track derives for one protagonist: the current segment, its resolved path and aim, and the playhead. It snapshots location and velocity and restores them at the end. See [scenes.md](scenes.md#3-camera-kinds).

**`CameraPath`**: a camera segment's path with its formulas resolved for one member: a world and a position per frame. See [scenes.md](scenes.md#3-camera-kinds).

**`CameraPoint`**: keyframe of a Catmull-Rom camera segment: a position the path passes through at its frame. See [scenes.md](scenes.md#3-camera-kinds).

**`CameraRig`**: `Runtime` holding the fake entity a protagonist's client looks through during a scene. See [scenes.md](scenes.md#4-the-rig-as-legacy).

**`CameraSegment`**: interface for camera segments on a camera track; kinds are fixed, Catmull-Rom, and Bezier, each owning its own points. See [scenes.md](scenes.md#3-camera-kinds).

**`CameraSnapshot`**: what a camera hold saves for restore: the player's location and velocity, with no flight. See [scenes.md](scenes.md#6-landing).

**`CameraTrackEntry`**: scene entry whose segments each give one camera path; the current segment becomes the `CameraHold`. See [scenes.md](scenes.md#3-camera-kinds).

**`CancelableEvent`**: interface of an event a verdict can deny, such as `BlockBreak`. See [events-and-handlers.md](events-and-handlers.md#event-entries).

**`CancelableEventEntry<E>`**: the shared entry for a cancelable event: `condition` and `cancel` formulas plus links. See [events-and-handlers.md](events-and-handlers.md#event-entries).

**`Candidate<E>`**: handler parameter that runs once per published entry of type `E` whose book applies to the subject; it is a `Values<E>`, so its fields are read on it (`entry.condition()`). See [events-and-handlers.md](events-and-handlers.md#parameters).

**Capability**: an engine specific feature set (such as `Tick` or the Minecraft traits) kept out of the engine neutral core. See [live-data.md](live-data.md#engines-and-traits).

**`CatmullRomCameraSegment`**: camera segment that passes through every one of its `CameraPoint`s, as legacy cinematics do. See [scenes.md](scenes.md#3-camera-kinds).

**Chain**: entries that lead to each other through links. Each link fills in what the next entry asks for. See [events-and-handlers.md](events-and-handlers.md#chain).

**Change operations**: the native storage operations (`set`, `add`, `multiply`, `max`, `min`, `setIfAbsent`, `append`, `remove`, `addAll`, `removeAll`, `put`, `clear`, `require`) the realm applies itself. See [stored-data.md](stored-data.md#change-operations).

**`Changed<T>(old, new)`**: lifecycle event fired when the value at a set of keys changes; for stored values it runs after the commit. See [stored-data.md](stored-data.md#lifecycle-events).

**`Changes`**: the value type of an update field; an ordered list of change lines, a transaction written in formula text, that the entry commits with `attempt()`. See [stored-data.md](stored-data.md#changes-fields).

**`Changing`**: core trait for entries that make their own `changes` before the chain goes on; without `Linking`, the entry picks its links itself, as the random gate does. See [events-and-handlers.md](events-and-handlers.md#changes-and-complete).

**`ChatHistory`**: `Runtime` holding a player's recent chat, including blocked messages, built on `HasChat`'s primitives. See [dialogue.md](dialogue.md#2-core-chat).

**`ChatHold`**: hold with no data that says this chat is held; it blocks other chat. See [dialogue.md](dialogue.md#2-core-chat).

**`ChatSent`**: event for a chat message going to a player, from the wire. See [dialogue.md](dialogue.md#2-core-chat).

**`check(formula)`**: the query graph step that type checks one formula. See [formula-language.md](formula-language.md#type-checking).

**Checks**: the one list of build time (KSP) and realm findings, where errors block publication and warnings and info never do. See [live-data.md](live-data.md#checks).

**`Chosen`**: chain record an option dialogue adds to its context: the 1 based index of the option picked. See [dialogue.md](dialogue.md#1-the-entry).

**`ChosenTarget`**: stored value `ChosenTarget(user, target)` naming the protagonist a panel user acts on, so the choice follows the user across devices. See [panel-engine-communication.md](panel-engine-communication.md) question 9.

**Clash**: what happens when an incoming step needs a hold type another interaction holds for the same protagonist. See [interactions.md](interactions.md#clashes).

**`ClientLoaded`**: wire event from `ServerboundPlayerLoadedPacket`: the client has loaded its world, also after a world change. See [scenes.md](scenes.md#7-preparation-waits).

**`ClientLoadedSource`**: source that turns the client's loaded packet into `ClientLoaded`, which releases a scene's readiness wait. See [scenes.md](scenes.md#7-preparation-waits).

**`ClientPosition`**: example wire event that is only a fake view, kept separate from `PlayerMove` because its effect differs. See [events-and-handlers.md](events-and-handlers.md#event).

**Command**: a hold (contributed by a derive), an event (it ran), and data (the node tree) at once. See [commands.md](commands.md).

**Command node**: a `literal`, `argument`, or `runs<Event>()` element of a command contribution; contributions merge into one tree per player. See [commands.md](commands.md).

**`complete()`**: how an action's handler ends: it applies the entry's changes and then follows its links. See [events-and-handlers.md](events-and-handlers.md#changes-and-complete).

**Condition** (chain): a yes or no on a link (whether to go this way) or on an entry (whether it may run at all). See [events-and-handlers.md](events-and-handlers.md#conditions).

**`Confirm`**: intent event for advancing, naming the step whose key offer took the press. See [dialogue.md](dialogue.md#6-the-key).

**`CollectionSource<Row, Key>`**: typed rows with a stable key, declared once and used by pickers, lists, graphs and search. See [collections.md](collections.md).

**Collection view**: which rows of a source one place reads: its restriction, order, search text and visible range. See [collections.md](collections.md#the-four-parts).

A **`ConfigurationSet<T>`** is an independently published resource containing a patch and its application mode. See [ownership and precedence](configurations.md#ownership-and-precedence).

A **configuration binding** names a slot where an owning type reads an applied style. See [declaring a use](configurations.md#declaring-a-use).

The **Configurations section** owns the ordered list of sets in a realm. See [ownership and precedence](configurations.md#ownership-and-precedence).

**`ConfirmationKey`**: the key a protagonist presses to confirm: jump, sneak, swap hands, left click, or right click. See [dialogue.md](dialogue.md#6-the-key).

**`ContentCommandRan`**: event a content command node runs; its handler fires the node's triggers with the arguments as context. See [commands.md](commands.md#end-to-end-in-content).

**`ContentReport`**: what an engine reports about its content: the publication it applied, or why it failed, so the panel shows "applied on N of M engines". See [panel-engine-communication.md](panel-engine-communication.md) question 10.

**`ContentTypes`**: where a catalog finds content types: the declarations each resource writes, the type each field holds, and what each bind computes. The realm answers binds by running them; published content answers from the declarations it carries. See [formula-language.md](formula-language.md#bind).

**Context (chain)**: the values a chain knows: what its entries gave, minus what one of them dropped. See [events-and-handlers.md](events-and-handlers.md#context).

**Context (formula)**: the interface `C` in `Var<T, C>` whose properties are the values a field's formulas see. See [formula-language.md](formula-language.md#formula-contexts).

**`ContinueForEachMember`**: action that goes on once for each player in a list and gives each way its `protagonist`. See [events-and-handlers.md](events-and-handlers.md#protagonist-is-an-ordinary-value).

**Conversion formula**: the creator formula that maps old stored values to a new variable type or keys; the default clears the values. See [migrations.md](migrations.md#the-conversion-formula).

**Creator type**: a `Definition` whose type is `Type`; exported types become type names and records get a constructor. A variable with fields gives a type too. See [formula-language.md](formula-language.md#definition).

**`CommandEntry`**: the literal root of a content command, with an `available` formula, built from `LiteralEntry` and `ArgumentEntry<T>`. See [commands.md](commands.md#end-to-end-in-content).

**`CueKeyframe`**: keyframe on a cue track whose links fire once when the playhead reaches or passes it, guarded by `CueFired`. See [scenes.md](scenes.md#8-skip-and-cues).

**`CueReached`**: live value for a cue keyframe whose frame the playhead has reached or skipped past; its handler fires the cue's links once. See [scenes.md](scenes.md#8-skip-and-cues).

**`CueTrackEntry`**: scene entry holding cue keyframes, each of which fires links once the playhead reaches it. See [scenes.md](scenes.md#8-skip-and-cues).

## D

**Deadline Event**: event entry that runs once at the instant it reads from a stored variable, also with nobody online. See [stored-data.md](stored-data.md#waiting-for-a-moment-in-a-variable).

**`DeadlineScope`**, **`DeadlineContext`**, **`CalendarContext`**, **`RequirementScope`**: what the formulas of a deadline event, a calendar event and a requirement read. See [formula-language.md](formula-language.md#formula-contexts).

**Decision phase**: the phase of handlers returning a `Verdict`; pure, never suspending, taking part in allow, deny, change, or pass. See [events-and-handlers.md](events-and-handlers.md#return-value-decides-the-phase).

**Dedupe key**: (connection, kind, client sequence number) when a packet has one, otherwise per connection order; never timing guesses. See [events-and-handlers.md](events-and-handlers.md#occurrences-and-dedupe).

**`Definition<T>`**: static entry holding a shared named value of any type, visible by name in the book and through imports. See [formula-language.md](formula-language.md#definition).

**`DefinitionScope`**: formula context for a `Definition`'s value, providing the definition's surroundings. See [formula-language.md](formula-language.md#formula-contexts).

**Demand**: per identity and key interest from a reader that could actually run; mirrors and lazy sources only work where there is demand. It is necessity in the `TrackedGraph`: a key is demanded when a path leads from an observer to it. See [live-data.md](live-data.md#demand).

**Derive**: a pure function over tracked inputs whose result type decides what it maintains. See [overview.md](overview.md#derive).

**Derived type**: a type built by `bind`, with a content id like a declaration's (`derived(resource, key)`, revision 1), reached through a query and never saved. See [formula-language.md](formula-language.md#bind).

**Developer migrator**: the step a developer writes to convert a stored type's data between two revisions. See [migrations.md](migrations.md#developer-migrator).

**`DialogueView`**: `Live` interface shared by the dialogue kinds, with `doneAt` and `render`; not core. See [dialogue.md](dialogue.md#3-the-dialogue-package).

**Domain check**: the realm check that judges every server that runs a book on its own, and finds a key that a server lacks. See [domains.md](domains.md).

**Domain**: a type whose valid values live elsewhere, such as the items or worlds a server has. A name on it in a formula gives a value, such as `minecraft.item.diamond`. See [domains.md](domains.md).

**`drop`**: formula function for `Changes` that ends a thing: its fields go, what has it as a key goes, and what points to it is emptied. See [stored-data.md](stored-data.md#drop).

**Dry run**: a read only evaluation of a migration against real stored values on every edit. See [migrations.md](migrations.md#checks-while-editing).

**`Due`**: durable time in Kotlin; a stored value with `at`. When `at` passes, the realm fires `Elapsed<D>`, whose stored handler settles once and removes the row. See [stored-data.md](stored-data.md#due).

**`dynamic()`**: the hook on every resource and entry type that tells the type system what its content means through builders. See [formula-language.md](formula-language.md#dynamic-what-content-means-to-the-type-system).

## E

**`Ease`**: speed curve toward the next point of a Bezier camera segment: `Linear`, `In`, `Out`, or `InOut`. See [scenes.md](scenes.md#3-camera-kinds).

**`EditExpectation.exists`**: authoring guard that a value location exists or not; it replaces `resource_exists`, and list operations guard only the items they name with it. See [panel-engine-communication.md](panel-engine-communication.md) question 12.

**`EditOutcome`**: result of an authored write block: `Committed` with the block's result, `Refused` with a message and problems, or `Unknown` when it is not certain that it was saved. See [authoring-writes.md](authoring-writes.md#kotlin-api).

**`EmbedBook<V, I, O>`**: entry that places a book inside another book; `instance` picks a new or listed instance, `inlets` and `outlets` come from the book's relays through `bind`. See [book-composition.md](book-composition.md#3-the-embed).

**`emit()`**: queues an event from a handler; it is decided after the current event finishes, without nesting. See [events-and-handlers.md](events-and-handlers.md#emitting).

**`Elapsed<D>`**: event fired on the realm when a `Due` of type `D` reaches `at`; carries the fired value as `due`. See [stored-data.md](stored-data.md#due).

**Engine**: runs published content through extensions (Paper, panel, future engines); engines share stored state only through the realm; cross-engine events travel directly between engine inboxes in 9a. `Engine(id)` is also an identity, keyed by the stable topology engine id, so what an engine knows (`Stored`) and is doing (`Live`) are ordinary values keyed by it. See [live-data.md](live-data.md#engines-and-traits).

**Engine kind**: the engine artifact an engine runs (the topology `EngineTarget.engine_id`, such as `typewritermc:paper`); open to third party engines and stored once in the topology. Each kind supplies its session ids and its `SessionTimings`, among them the vacancy, and interactions stay inside one kind. See [live-data.md](live-data.md#session).

**Equal starts**: starts of the same entry, for the same player, with the same values, in one tick. They count once only when they come straight from an event that one player actively caused, as with an autoclicker, which `Origin` tells. Everything else always runs: every later step of a chain, events a rule raises, variable changes, deadlines, calendar moments, ticks, events without a player, and events a player undergoes. Decided 2026-12-28, being built. See [events-and-handlers.md](events-and-handlers.md#tick-pipeline).

**`EnginePart`**: marker for a class or object an extension adds to an engine; KSP finds it by supertype and generates its `EnginePartProvider`, which asks for each constructor parameter by its class. See [events-and-handlers.md](events-and-handlers.md#engine-parts).

**Resource reader** (`ResourceReader`): the one reader every accessor resolves through (`read`, `has`, `items` at a path from the entry's root): a plain stored value, a `Var`, and a nested record field. See [events-and-handlers.md](events-and-handlers.md#reading-entry-values).

**Entry record**: what an entry gave a chain, keyed by that entry and the name. A second visit replaces it, and a drop takes it away. See [events-and-handlers.md](events-and-handlers.md#context).

**`Values<R : Resource>`** exposes the resource identity, subject and context. Generated accessors select nested records and suspending calls read their leaves. See [reading entry values](events-and-handlers.md#reading-entry-values).

**`Evaluation`**: result of evaluating a formula: a `Value`, or `Failed` with the location and a `FormulaFailure`. See [formula-language.md](formula-language.md#exceptions).

**Event**: a plain Kotlin type saying one thing happened, one type per meaning; every event is a `@TypewriterType`, so it crosses engines as its catalog value. See [events-and-handlers.md](events-and-handlers.md#event).

**`EventContext<E>`**: formula context of an event entry's fields, adding `event: E`. See [events-and-handlers.md](events-and-handlers.md#event-entries).

**`EventKey<S>`**: one key of a source, the subject an occurrence is for and the subscription it was emitted for (`Unit` for a plain event); a source's demand is the set of keys some handler could run for. See [events-and-handlers.md](events-and-handlers.md#writing-a-source).

**`EventEntry<E>`**: the shared entry for an event that cannot be denied: a `condition` formula plus links. An extension writes only the event and its source. See [events-and-handlers.md](events-and-handlers.md#event-entries).

**`EventShape<E>`**: the engine part KSP generates for every concrete event class: its subject, the kind of that subject, and every identity field, so the runtime reads them without reflection. See [events-and-handlers.md](events-and-handlers.md#what-ksp-generates).

**Event result** records `Done`, `Denied(reason)`, `Failed(reason)`, `NotHandled` or `Unknown` for one intended destination. See [routing](live-data.md#routing).

**Event without a subject**: an event such as `Tick` whose handler parameters become a query, running once per match. See [events-and-handlers.md](events-and-handlers.md#events-without-a-subject).

**`EveryTick`**: core `TickSubscription` object for a handler that runs every tick. See [events-and-handlers.md](events-and-handlers.md#subscribed-events).

**`Exits`**: core `Live` per member and way out: which interactions it may end and whether leaving is allowed now. See [interactions.md](interactions.md#gesture-ways-out).

**Exceptions**: a throwing provider or the recursion limit fails one evaluation: text shows a fallback, conditions are not met, changes are not applied. See [formula-language.md](formula-language.md#exceptions).

**`exports { }`**: `dynamic()` builder saying what other resources get when they name this one. See [formula-language.md](formula-language.md#scope-and-exports).

## F

**`FakeEntity`**: a per viewer entity that exists only on the wire, so a crash leaves nothing; its base is node 14b; the camera (18b) and NPCs (21) build on it. See [scenes.md](scenes.md#4-the-rig-as-legacy).

**Fields** (variable): the named values a variable holds when it holds more than one. The variable then gives the thing itself, not a copy. See [stored-data.md](stored-data.md#one-value-or-the-thing).

**Finder**: a `Live` type plus producing handlers that finds a value for a handler, such as the nearest NPC. See [live-data.md](live-data.md#finders-are-mirrors).

**`fire()`**: begins a chain from a start's entry: it makes the entry's changes and follows its links. See [events-and-handlers.md](events-and-handlers.md#firing-and-triggered).

**`FixedCameraSegment`**: camera segment for a still shot at one position; with an aim of `At` it pans to follow a spot. See [scenes.md](scenes.md#3-camera-kinds).

**`follow`**: formula function that walks from one thing to the next and gives everything it can reach, each once. See [formula-language.md](formula-language.md#standard-library).

**Follow up**: a block on a verdict (`allow { }`, `deny { }`, `pass { }`) that runs when the final outcome matches it. See [events-and-handlers.md](events-and-handlers.md#follow-ups-and-cancel).

**Formula**: a creator or extension expression in its own typed language with its own interpreter, separate from v1 portable expressions. See [formula-language.md](formula-language.md).

**`FormulaAudienceEntry`**: the one formula audience: a protagonist is in while its `criterion` is true, and it can have child audiences. See [live-data.md](live-data.md#audiences).

**`FormulaFailure`**: why one formula evaluation failed: a provider threw, overflow, division by zero, not finite, recursion limit, or no value. See [formula-language.md](formula-language.md#exceptions).

**Formula kind**: Pure, Stored, or Live, the strongest kind a formula calls, which decides where it can run. See [formula-language.md](formula-language.md#where-formulas-run).

**`FormulaReads`**: what a formula or part can read, computed by the checker at publish. It decides the formula's kind and its memo key, so a formula is identified by what it reads, not by who asked. See [formula-language.md](formula-language.md#what-a-formula-reads).

**`FormulaReference`**: one reference in formula source: a text span, the resource it points at, and for a value of the chain the name under which that entry gives it. See [formula-language.md](formula-language.md#the-formula-primitive-in-kotlin).

**Formula start**: a chain start that fires when a formula turns true or whenever its output changes. See [formula-language.md](formula-language.md#formula-starts).

**`FormulaSnapshot`**: one streamed answer to `WatchFormula` with diagnostics, result type, completions, and hover. Planned for node 2, not built. V1 has the calls `CompleteFormula`, `DisplayFormula` and `ExplainFormula`, for completions, for the text with current names, and for problems and types. See [formula-language.md](formula-language.md#watchformula).

**Forwarding**: a start fired into an entry already in a running interaction joins that interaction when the trigger type is marked forwardable. See [interactions.md](interactions.md#creation-and-membership).

**Function typed field**: a `Var` whose `T` is a function type (`FunctionTypeTemplate`); its text is the body with the parameters in scope. See [formula-language.md](formula-language.md#function-typed-fields).

## G

**`GaveUp`**: live value for a queued step whose `giveUp` rule is true or whose book no longer applies; its handler leaves the queue. See [interactions.md](interactions.md#the-queue).

**`GeneratedProviderLoader`**: loads the KSP generated formula providers. See [formula-language.md](formula-language.md#members-and-providers).

**Generation**: counter on steps and interactions so events and writes for a finished owner are dropped. See [stored-data.md](stored-data.md#identities-end).

**`giveUp`**: step rule, a formula: when true, a queued step leaves the queue. See [interactions.md](interactions.md#the-queue).

**Global record**: a chain context record keyed by type only that describes the chain as a whole; newest wins, never removed. See [events-and-handlers.md](events-and-handlers.md#context).

**Grace (hold)**: the short delay (about 10 ticks) before a hold that stopped being returned is removed and restored. See [interactions.md](interactions.md#grace-and-adoption).

A **field group** places related fields together in a presentation. An [inspector contribution](configurations.md#inspector-interactions) lets a feature add its own section to another type's inspector.

## H

**`GuardedTransaction`**: a `Transaction` that also has `require`; declaring it in the signature tells codegen and the checker that the write can be refused. See [stored-data.md](stored-data.md#transaction-functions).

**Handler**: a Kotlin function with the event as receiver; parameters decide when and where it runs, the return type decides its phase. See [events-and-handlers.md](events-and-handlers.md#handler).

**`HasBlock`**: part interface for types with block coordinates, with `withBlock` returning the receiver's own type. See [minecraft-types.md](minecraft-types.md#part-interfaces).

**`HasChat`, `HasInventory`, `HasHealth`**: example live capability traits an engine provides for its identities, each small and for one capability. See [live-data.md](live-data.md#live-capability-traits).

**`HasAttributes`**: Minecraft capability trait that sets and removes keyed, transient attribute modifiers. See [interactions.md](interactions.md#gesture-ways-out).

**`HasRotation`**: part interface for types with yaw and pitch, with `withRotation` returning the receiver's own type. See [minecraft-types.md](minecraft-types.md#part-interfaces).

**`HasVector`**: part interface for types with x, y, and z, with `withVector` returning the receiver's own type. See [minecraft-types.md](minecraft-types.md#part-interfaces).

**`Held`**: core `Live` value per protagonist naming which interaction holds each Hold type, and which steps have settled. See [interactions.md](interactions.md#clashes).

**`HeldBy`**: who holds a Hold type: its interaction, priority, and whether it is protected. See [interactions.md](interactions.md#clashes).

**Hold**: a live, never saved change to how something looks or behaves on an engine, held while a derive returns it. See [interactions.md](interactions.md#holds).

**Holder**: an identity that can run a step or hold a Hold: `Protagonist`, `Session`, or `Engine`. A Hold has exactly one as a `@Key`. See [interactions.md](interactions.md#the-holder-is-a-key).

**`HoldersOf`**: engine graph query naming the engines that hold a subject now, from this engine's claims and the sessions it follows; a vacant session has no holder, and `Online` says whether a subject has a live session. See [live-data.md](live-data.md#session-presence).

**Holds** (of a variable): what is in it: one value of a type with a default, or fields. Not the same as a Hold. See [stored-data.md](stored-data.md#variables).

**`HoldType`**: the id of a Hold's type, the unit clashes compare. See [interactions.md](interactions.md#clashes).

**Hot publish**: publishing content while things run; content is a tracked input, so whatever read it reruns. See [live-data.md](live-data.md#hot-publish).

**`HotbarScrollHold`**: hold taken only by a step that uses the wheel; it blocks slot changes. See [dialogue.md](dialogue.md#5-the-wheel).

**`HotbarSlotChanged`**: raw event with `from` and `to` slots, from `PlayerItemHeldEvent`. See [dialogue.md](dialogue.md#5-the-wheel).

## I

**`Id`**: a key that Typewriter fills, so each call of the variable makes a new thing. See [stored-data.md](stored-data.md#making-one).

**Identity**: catalog parent type for anything stored data can be about and that can end. See [stored-data.md](stored-data.md#identity).

**`Import`**: `Import(book, alias)` brings another book's exports into a book's contents scope. See [formula-language.md](formula-language.md#imports).

**Importer**: a separate one time tool that moves legacy 0.9 content and data into the new model. See [migrations.md](migrations.md#importer-for-09).

**`InAudience`**: `Live` mirror for a protagonist being inside an audience node. Since when is on `AudienceMember`. See [live-data.md](live-data.md#audiences).

**Input**: a value an entry asks for, filled in on every link that leads to it. See [events-and-handlers.md](events-and-handlers.md#inputs-and-values).

**`InSteps`**, **`InStep`**: core `Live` per member listing their running steps, each with its interaction and whether that interaction is leavable. See [interactions.md](interactions.md#the-rule).

**Inlet**: see `BookInlet`.

**`initiated_by`**: the principal a trusted service names as behind a commit (the player behind an in game capture), taken from `Origin`; recorded for history, never used for authorization. See [authoring-writes.md](authoring-writes.md#principles).

**Input hold**: whatever currently holds the protagonist's input and so decides which raw key becomes an intent event. See [interactions.md](interactions.md#input-holds).

**`input(name, type, default)`**: asks the creator for a value a migration cannot decide alone. See [migrations.md](migrations.md#the-xmigrations-hook).

**`InstanceChoice<V>`**: the instance an embed uses: `New(values)` makes one, `Existing(keys)` picks listed ones, `All` takes every listed one. See [book-composition.md](book-composition.md#3-the-embed).

**Intent event**: an event such as `Confirm` made from raw input only when the key is the one offered. Input with one holder needs none. See [events-and-handlers.md](events-and-handlers.md#event).

**Interaction**: the running group of steps that one start produced, and an identity. See [interactions.md](interactions.md#interactions).

**`InteractionContext`**: core formula context of an entry in a chain: `engine`, its inputs, and what the entries before it gave. It promises no `protagonist`. See [formula-language.md](formula-language.md#formula-contexts).

**`InteractionStart`**: stored value keyed by the interaction: the entry and context it began with, for restarting it. See [interactions.md](interactions.md#steps).

**`interpolate()`**: provider that decides how a value enters a text template; `RichText` escapes tags by default. See [formula-language.md](formula-language.md#text-templates).

**Interpreter**: the formula interpreter in the `formula` module, shared by realm and engines, that parses, binds, runs, and records reads. See [formula-language.md](formula-language.md#interpreter).

**`Island`**: example of an identity that an extension owns, such as an island of another plugin. See [stored-data.md](stored-data.md#identity).

## J

**`JumpLock`**: hold that weakens jumping while Jump is the offered key, restored after a crash. See [dialogue.md](dialogue.md#6-the-key).

**`JumpLocked`**: snapshot record of the `JumpLock` hold; nothing needs saving, so it only marks the lock for restore after a crash. See [dialogue.md](dialogue.md#6-the-key).

## K

**Key** (variable): a name and a type that say which one a stored value is. See [stored-data.md](stored-data.md#keys).

**Keyed hold**: a hold with `@Key` fields beyond the holder, so one holder can hold many holds of one type, such as `NpcView`. See [interactions.md](interactions.md#keyed-holds).

**`KeyOffer`**: `Live` value in which a step or a way out (`by`) asks for a key press, carrying the event a press emits (`press`). Offers do not clash; the newest takes presses. See [dialogue.md](dialogue.md#6-the-key).

**`KeyPressed`**: raw event for one of the confirmation keys. See [dialogue.md](dialogue.md#6-the-key).

**Keys**: what says which one a stored value is: none (one for everyone), one, or several in order. A key is an identity, an `Id`, text, a whole number, a world or a choice. In Kotlin it can also be a `Set` of identities (symmetric). Only identities are built. See [stored-data.md](stored-data.md#keys).

**`KeysLeft`**: `Live` value saying which keys a camera or lock leaves usable. See [dialogue.md](dialogue.md#6-the-key).

**`KeyWayOutEntry`**: way out that offers a key whose press emits `LeaveAsked`, offered only while leaving is allowed. See [scenes.md](scenes.md#9-the-key-way-out).

## L

**Lane**: not a separate concept; the hold type is the lane, and two things clash only on the same hold type and keys. See [interactions.md](interactions.md#holds).

**`leavable`**: step rule formula saying whether the player may leave; one running step that is not leavable blocks leaving the interaction. See [interactions.md](interactions.md#the-rule).

**`LeaveAsked`**: core intent event that ends interactions and fires the way out's links. See [interactions.md](interactions.md#leaving).

**`LeaveEntry`**: action that ends the protagonist's leavable interactions, or fires `refused`; any trigger can fire it. See [interactions.md](interactions.md#action-way-out).

**`Leash`**, **`LeashCenter`**, **`LeashEntry`**: the walk away way out: a hold under an audience, its snapshot of where the player stood, and the entry with its radius. See [interactions.md](interactions.md#gesture-ways-out).

**Lifecycle events**: `Added<T>`, `Changed<T>(old, new)`, and `Removed<T>`, fired for every stored value, hold, and mirror. See [stored-data.md](stored-data.md#lifecycle-events).

**`Link`**: one way on from an entry: where it leads, its condition, and the values for the inputs there. See [events-and-handlers.md](events-and-handlers.md#starts-and-what-can-be-linked-to).

**Link query**: a link field in formula mode, returning references at publish (`page.elements.filter { it is StepEntry }`). See [formula-language.md](formula-language.md#link-fields-as-queries).

**`Linking`**: core trait for entries that go on through all their `triggers`, or their `refused` links when the changes were refused. See [events-and-handlers.md](events-and-handlers.md#changes-and-complete).

**`Live`**: an immutable mirror of engine state, keyed by identities, never saved, maintained only while demanded. See [live-data.md](live-data.md#live-mirrors).

**Live anchor**: the one live trait parameter that pins a handler to an engine; a second one is read through its mirror. See [events-and-handlers.md](events-and-handlers.md#where-a-handler-runs).

**Live capability trait**: an engine provided interface (`HasChat`, `HasInventory`) giving live access and effects; the engine's implementation places each one on a worker or the owner thread. See [live-data.md](live-data.md#live-capability-traits).

**Lookup order**: names resolve innermost first: lambdas, context, element, page, book, imports, top level providers. See [formula-language.md](formula-language.md#lookup-order).

## M

**`MayEnter`**: `Live` mirror for a protagonist being able to take a place in an audience node, decided by the engine they are on. See [live-data.md](live-data.md#audiences).

**`MinecraftItem`**: the item form built from an item type, an amount, and its `ItemComponents`: what it changes on the defaults of its type (`Inherited`), or exactly these components (`Exact`). See [minecraft-types.md](minecraft-types.md#item-forms).

A **`Patch<T>`** supplies a subset of a concrete record's fields. An omitted key leaves the field to another source. An explicit null supplies a value when the field is nullable. See [defaults and authoring](configurations.md#defaults-and-authoring).

**Membership (interaction)**: every entry reachable from a start through trigger links, computed at publication. See [interactions.md](interactions.md#creation-and-membership).

**Migration**: the step that makes stored data or running interactions follow a content or type change. See [migrations.md](migrations.md#when-a-migration-is-needed).

**`MigrationResources`**: the realm's database schema patches, unrelated to content and data migrations. See [migrations.md](migrations.md).

**`MigrationScope`**: the formula scope migration inputs see; it contains `old`. See [migrations.md](migrations.md#pendingmigration).

**Milestones**: alpha is the first closed beta release (the PR stack), beta is added during the closed beta, after comes after the closed beta, someday has no plan. See [closed-beta-roadmap.md](closed-beta-roadmap.md).

**Mirror**: see `Live`. See [live-data.md](live-data.md#live-mirrors).

**`Mirror<K, V>`**: the generic `Live` type for a value type that says on its own what it means, such as `Mirror<Protagonist, Position>`. See [live-data.md](live-data.md#generic-mirrors).

**Mirror reader**: the read only formula call KSP generates from a `Live` type, such as `health` or `inRegion(arena)`. See [live-data.md](live-data.md#reading-a-mirror-in-a-formula).

## N

**NATS JetStream**: store for short lived data (`sessions` and `observations` KV buckets); never holds stored data or `Due`. See [live-data.md](live-data.md#nats-jetstream).

**`NearestNpc`, `NearbyNpcs`**: example finder mirrors; the second shows an entry reference as a parameter key. See [live-data.md](live-data.md#finders-are-mirrors).

**`NoOptions`**: live value for an option dialogue where no one has an option shown; the step moves on. See [dialogue.md](dialogue.md#7-choosing).

**`NotReadyEntry`**: way out for a member whose scene preparation ended `Failed` or `TimedOut`; when leaving is blocked, the member plays on. See [scenes.md](scenes.md#7-preparation-waits).

**`now`**: the time, fixed per evaluation; in a `Changes` field it is the realm commit time. See [formula-language.md](formula-language.md#time-and-randomness).

**`NpcActivity`**: example `Runtime` for a running NPC activity, created on `Added<NpcRunning>`. See [interactions.md](interactions.md#runtime-objects).

**`NpcRunning`**: the hold whose holder (server or protagonist) decides NPC scope. See [interactions.md](interactions.md#npc-scope).

**`NpcView`**: example keyed hold, one per NPC shown to a viewer. See [interactions.md](interactions.md#keyed-holds).

## O

**Objective**: an entry system of its own (display, tracking, progress) whose criteria are formulas. See [live-data.md](live-data.md#audiences).

**`observations` KV bucket**: per realm NATS KV bucket through which a reader on one engine demands a mirror and producers on other engines publish its values. See [live-data.md](live-data.md#demand-across-engines).

**Occurrence**: one real happening that may reach several sources; sources of the same meaning join it. See [events-and-handlers.md](events-and-handlers.md#occurrences-and-dedupe).

**`OccurrenceId`**: the id a `Sink` gives one event, kept in the context of its handlers and chains; `Candidate` fields and the seed of a chain roll from it. See [events-and-handlers.md](events-and-handlers.md#the-seed-of-a-chain).

**`OfferedKey`**: hold naming the one key a player's press goes to now and the event it emits; not counted in clashes. See [dialogue.md](dialogue.md#6-the-key).

**Offline changes**: stored data changing while its protagonist is offline; stored only handlers run on the realm, live handlers may miss it. See [stored-data.md](stored-data.md#offline-changes).

**`onClash`**: step rule: `Drop` (default), `Queue`, or `Replace`. See [interactions.md](interactions.md#clashes).

**`OnClash`**: step rule for a start that meets a running step: `Drop`, `Queue`, or `Replace`. See [interactions.md](interactions.md#steps).

**`Online`**: engine graph query saying whether a subject has a live session, held or vacant, from this engine's claims and the sessions it follows. See [live-data.md](live-data.md#session-presence).

**`OnlinePlayer`**: `Live` value of the basic extension for one connection of a player, keyed by its `Session`, with the name they show now, read by the panel's target list. See [panel-engine-communication.md](panel-engine-communication.md) question 9.

**`OnlineSessions`**: the sessions an engine has right now, one observable set its engine kind supplies (Paper's online players, the panel's open tabs), each with the instant it connected, which its claim carries; the engine claims each session added, leaves each one removed vacant, and refreshes only sessions in the set. See [live-data.md](live-data.md#session).

**`onRejoin`**: step rule: `Drop` (default), `RestartStep`, or `RestartInteraction`. See [interactions.md](interactions.md#leaving-and-rejoining).

**`OnRejoin`**: step rule for a protagonist who returns: `Drop`, `RestartStep`, or `RestartInteraction`. See [interactions.md](interactions.md#steps).

**`OptionDialogueEntry`**: step entry that shows a speaker, a text, and options, and chains to the chosen option. See [dialogue.md](dialogue.md#1-the-entry).

**`OptionView`**: the view of an option dialogue: its format, text, options, selection, and typing times, which render to chat. See [dialogue.md](dialogue.md#4-what-the-option-dialogue-asks-for).

**Origin**: who caused an occurrence (session and `PrincipalId`), filled by the source beside the event, never an event field. A source must leave it out when nobody did it, also when a player is only involved, because it decides whether equal starts count once; handlers ask for it as the `Origin` parameter. See [events-and-handlers.md](events-and-handlers.md).

**`Outcome`**: handler parameter with the final outcome; it lets an after handler also see denied events. See [events-and-handlers.md](events-and-handlers.md#follow-ups-and-cancel).

**Outlet**: see `BookOutlet`.

**Owed state**: the guideline to store what is owed, not what happened, so a live handler can act whenever the protagonist is online. See [stored-data.md](stored-data.md#offline-changes).

**`own`**: `PaperEvents.own(player) { ... }` marks a game change as Typewriter's own, so its Paper event makes no Typewriter event; other plugins still see it. See [events-and-handlers.md](events-and-handlers.md#writing-a-source).

**Owner**: the key identities of a stored value; it is removed when any of them ends. See [stored-data.md](stored-data.md#owners-and-lifetime).

## P

**Panel engine**: the engine next to the realm that holds each panel tab's session and runs its handlers and derives; the tab is a thin client. See [engines.md](engines.md#engine-communication).

**`PaperWire`**: the Paper engine's helper that turns packets into sources and sends Typewriter's own packets, like `PaperEvents` for Paper events. See [packets.md](packets.md).

**`PaperProtagonist`**: the Paper engine's live object for a protagonist, implementing traits such as `HasChat` and `HasInventory`. See [live-data.md](live-data.md#live-capability-traits).

**`PaperPlayerState`**: what an online player is like now on Paper, such as `health`. It only reads, so a [writer](live-data.md#writers) takes it where it may not take `PaperProtagonist`.

**`PaperPlayerFormulas`**: example engine implementation of a capability's formula function interface, checked for completeness by KSP. See [formula-language.md](formula-language.md#members-and-providers).

**`PaperServer`**: the live trait of the `Engine` identity on Paper, as `PaperProtagonist` is for a protagonist. See [panel-engine-communication.md](panel-engine-communication.md) question 10.

**`papi(...)`**: PlaceholderAPI provider function, backed by a `Tick` mirror polled only where used. Takes `engine: Engine` as a context parameter. See [formula-language.md](formula-language.md#standard-library).

**`PendingMigration`**: core resource storing a migration's creator inputs as `Var` values; unfinished inputs block publication. See [migrations.md](migrations.md#pendingmigration).

**Phase**: decision or after, chosen by a handler's return type. See [events-and-handlers.md](events-and-handlers.md#return-value-decides-the-phase).

**`Player`**: a trait in older examples that does not exist. Code asks for a small one, such as `HasChat`, and core code says protagonist, never player. See [events-and-handlers.md](events-and-handlers.md#event).

**`PlayerContext`**: core formula context read for one player, adding `protagonist` to `InteractionContext`. See [formula-language.md](formula-language.md#formula-contexts).

**`PlayerMove`**: example Paper event that really moves the player. See [events-and-handlers.md](events-and-handlers.md#event).

**`Playhead`**: stored row per scene step with the frame, the instant it stood there, and the waits that pause it for everyone. See [scenes.md](scenes.md#1-the-step-and-the-playhead).

**`PlaySceneEntry`**: the step that plays a scene page, with `waitAtMost` for preparation waits. See [scenes.md](scenes.md#1-the-step-and-the-playhead).

**Portable expression**: the v1 panel operation encoding, unrelated to formulas and never reused by them. See [formula-language.md](formula-language.md).

**Portable kernels**: the Kotlin and Dart implementations of `operations.yaml` that keep panel and realm expression results equal; formula stdlib providers may call the Kotlin ones as a library. See [formula-language.md](formula-language.md#standard-library).

**`PotionHold`**: hold keyed by protagonist and effect that applies one potion effect at a level. See [interactions.md](interactions.md#end-to-end).

**`PotionSegment`**: segment of a potion track: the effect and its level over a frame range. See [scenes.md](scenes.md#2-a-track-derives-a-hold-that-exists).

**`PotionTrackEntry`**: scene entry whose active segments each derive a `PotionHold`, so one track plays several effects. See [scenes.md](scenes.md#2-a-track-derives-a-hold-that-exists).

**`Prepared`**: stored row with how a member came through a preparation wait (`Readiness`), kept until the step ends. See [scenes.md](scenes.md#7-preparation-waits).

**Preview**: adds a `Simulating(mode)` stored value to the previewed step; handlers run for real unless they check it. See [interactions.md](interactions.md#preview-and-recording).

**`PrincipalId`**: an authenticated party, `kind` plus `id` (user, service, minecraft, realm), derived from the transport credential. See [authoring-writes.md](authoring-writes.md#the-contract).

**Priority (hold)**: the highest priority derive wins when several produce the same hold type, holder, and key; a tie is a check warning. See [interactions.md](interactions.md#priority).

**Priority (verdict)**: the inherited entry priority a verdict carries; changes apply low to high and the highest decides allow versus deny. See [events-and-handlers.md](events-and-handlers.md#verdicts).

**`produces { }`**: `dynamic()` builder declaring the chain context records an entry adds for downstream entries. See [formula-language.md](formula-language.md#dynamic-what-content-means-to-the-type-system).

**Protagonist**: the engine neutral person (a Minecraft player, also the panel user) that owns stored data; named `protagonist` in formulas. Portable form: `Protagonist(principal: PrincipalId)`, the account it comes from; nothing mints it. A linked panel tab (beta) reports as the player's protagonist. See [stored-data.md](stored-data.md#identity).

**Protagonist delivery** means asking each distinct engine holding a session of that protagonist. See [routing](live-data.md#routing).

**`ProtagonistJoined`**: core event fired when a protagonist with no session gets one. See [live-data.md](live-data.md#session).

**`ProtagonistLeft`**: best effort core event fired by the last holder when a protagonist has no session left anywhere. See [live-data.md](live-data.md#session).

**`protected`**: step rule, a formula: while true, an incoming `Replace` queues instead. See [interactions.md](interactions.md#clashes).

**Provider**: KSP generated per type code (`XFormulaProvider`) that supplies formula members and operators. See [formula-language.md](formula-language.md#members-and-providers).

**Publication transaction**: the one transaction that runs every pending migration and switches the content, all or nothing. See [migrations.md](migrations.md#the-publication-transaction).

**`PublishScope`**: formula context for fields the realm evaluates at publish (book instances); pure values only. See [formula-language.md](formula-language.md#formula-contexts).

## Q

**Query graph**: the realm's incremental computation with early cutoff and the one tracked read mechanism for realm checks and searches (`dynamic()`, formula checks); stored reads are inputs too; it replaces `ReverseDependencyIndex`. See [formula-language.md](formula-language.md#query-graph) and [closed-beta-roadmap.md](closed-beta-roadmap.md).

**Queue (clash)**: an incoming step waits until it can start, giving up through a formula, when its book stops applying, or when its interaction ends. See [interactions.md](interactions.md#clashes).

**`QueuedContext`**: member context of a queued step that adds how long it has waited. See [interactions.md](interactions.md#steps).

**`Queued<E>`**: stored row of a step waiting for its holds. See [interactions.md](interactions.md#the-queue).

## R

**`random(...)`**: formula randomness seeded by (run, place), so rechecking agrees and a new run rolls again; the run is the chain's seed record, the write, or the event, depending on the context. See [formula-language.md](formula-language.md#time-and-randomness).

**`RecordScope<T>`**: a scope positioned at a record value inside an entry; an entry is a record, so `Values<E>` is a `RecordScope<E>` at the root. Accessors are generated on it. See [events-and-handlers.md](events-and-handlers.md#reading-entry-values).

**`Readiness`**: the result of a preparation wait: `Ready`, `Failed(reason)`, or `TimedOut`. See [scenes.md](scenes.md#7-preparation-waits).

**`RealmAuthoring`**: the saved authoring of one realm as an engine part uses it, with `follow`, `read` and `edit`. A client that knows only the catalog, with `catalog()` and `prepare`, is not built. See [authoring-writes.md](authoring-writes.md#kotlin-api).

**`RealmMembership`**: who belongs to a Realm right now, the hosts its rollout converges, with lease semantics (a host stays a member until silent for longer than a short grace); read from repeated presence probes today (`ProbedRealmMembership`), from leased presence rows later. See [realm-rollout.md](realm-rollout.md#members).

**`RealmRollout`**: keeps a Realm's hosts on its target deployment, converging each member on its own; a candidate commits once every current member proved it, and a host that leaves never blocks the others. See [realm-rollout.md](realm-rollout.md).

**Realm target**: the deployment a Realm wants its members to run: the committed one, or a candidate while it is proved. See [realm-rollout.md](realm-rollout.md#the-model).

**`resource.relay`**: relation family of relays; an endpoint in it accepts any resource, and a link through a relay is valid when every link it becomes after rewiring is valid. See [book-composition.md](book-composition.md#2-inlets-and-outlets).

**`Ready`**: `Live` value saying a queued step may begin or replace now. See [interactions.md](interactions.md#the-queue).

**Realm**: the backend that owns stored data, `Due`, publication, checks, and routing of what it owns. See [live-data.md](live-data.md#routing).

**`RealmCheckProvider`**: the existing realm check interface through which core and extensions report findings. See [live-data.md](live-data.md#checks).

**`Ref<Endpoint, T>`**: an authored relation to resource `T` through endpoint `E` of a `@ReferenceContract`; runtime values hold the identity of the entry instead (`npc: ResourceIdentity<NpcEntry>`). See [stored-data.md](stored-data.md#identity).

**`Removed<T>`**: lifecycle event fired when a value is removed; for mirrors it cancels suspended handlers that resolved it. See [stored-data.md](stored-data.md#lifecycle-events).

**`require(condition, message)`**: change operation guard; when false at commit the whole transaction fails. See [stored-data.md](stored-data.md#change-operations).

**Requirement**: a condition that every write to a variable must meet, reading `value`, `previous`, the keys and other stored variables as they are after the write. See [stored-data.md](stored-data.md#requirements).

**`ResourceType`**: what `typeOf` or `authoredTypeOf` answers for a resource: complete once every type parameter has an argument, partial with the fields already known while one is missing. See [formula-language.md](formula-language.md#bind).

**`RestoreSnapshot<H>`**: core event that runs once when a hold really ended, after grace, to put back what its snapshot saved; also after a rejoin. See [interactions.md](interactions.md#snapshot-and-restore).

**`RichText`**: text type whose `template` provider (MiniMessage) comes from the Minecraft capability. See [formula-language.md](formula-language.md#text-templates).

**Routing** resolves a fixed destination set from demand driven session queries, with [activation checks](live-data.md#routing) on each attempt. Stored writes go to the realm.

**`Running<E>`**: stored row of a running step: its entry, subject, context, and `startedAt`. Handlers and derives take it as a parameter or receiver; it is a `Values<E>`. See [interactions.md](interactions.md#steps).

**`RunningAudienceEntry`**: audience a protagonist is in while one of its `during` steps runs. See [interactions.md](interactions.md#lifetime-running-audiences).

**`Runtime`**: a mutable local object on one server, never saved, with a creator lifetime; created by returning it from a handler. See [interactions.md](interactions.md#runtime-objects).

## S

**Scene**: a step that plays a scene page: tracks derive Holds at the frame of a shared `Playhead`. See [scenes.md](scenes.md).

**`ScenePlaying`**: `Live` value saying a scene page plays for a member, with the step, context, and playhead its tracks read. See [scenes.md](scenes.md#1-the-step-and-the-playhead).

**`scope(target) { }`**: `dynamic()` builder saying what one own field's formulas, or my contents, can see. See [formula-language.md](formula-language.md#scope-and-exports).

**`scopeAt(field)`**: query graph step computing the scope a field's formulas see. See [formula-language.md](formula-language.md#query-graph).

**`Selected`**: live value for the option a protagonist has selected: its index among the options shown. See [dialogue.md](dialogue.md#4-what-the-option-dialogue-asks-for).

**Server move**: a leave plus a rejoin; the session is kept and everything else follows its own rule. See [live-data.md](live-data.md#multiple-servers).

**`ServerReport`**, **`Reporter`**, **`Reported`**: how a server tells which keys it has, such as worlds and items, and facts about them. The picker, formula completion and the domain check read those reports. See [domains.md](domains.md).

**`Serving<S>`**: an open source as the engine keeps it, told each net change of its keys through `changed(opened, closed)` and closed when none is left. See [events-and-handlers.md](events-and-handlers.md#writing-a-source).

**`Session`**: identity for one connection of a protagonist, `Session(protagonist, id: SessionId)`. See [live-data.md](live-data.md#session).

**`SessionArrived`**: fired by the engine that takes a session, at its claim, each time it takes one. See [live-data.md](live-data.md#session).

**Session delivery** targets the one engine holding that connection through its [event inbox](live-data.md#routes).

**`sessions` KV bucket**: NATS KV bucket with one key per session, held by its engine and refreshed with a TTL, or vacant with a TTL equal to the vacancy once its protagonist left; an expired key ends the session. See [live-data.md](live-data.md#nats-jetstream).

**`Settable<T>`**: generated reader and write target for a `stored()` declaration, with left out keys filled from scope. See [stored-data.md](stored-data.md#reading).

**`ShownOptions`**: live value listing the option indices that are available to one protagonist. See [dialogue.md](dialogue.md#4-what-the-option-dialogue-asks-for).

**`SidebarHold`**: example display hold derived from `InAudience`, with its text as a tracked parameter and a handler on `Changed<SidebarHold>`. See [live-data.md](live-data.md#audiences).

**`Simulating(mode)`**: stored value marking a previewed step. See [interactions.md](interactions.md#preview-and-recording).

**`SkipSegment`**: segment of a skip track in which a confirm jumps the playhead to the segment's end. See [scenes.md](scenes.md#8-skip-and-cues).

**`SkipTrackEntry`**: scene track whose segments offer a key that jumps the playhead past the segment. See [scenes.md](scenes.md#8-skip-and-cues).

**`Snapshot<H>`**: handler parameter that reads and writes a hold's stored snapshot. See [interactions.md](interactions.md#snapshot-and-restore).

**`Sink`**: what a source hands an event to; it decides the verdict and applies the outcome. See [events-and-handlers.md](events-and-handlers.md#writing-a-source).

**Source**: turns something outside Typewriter into events, lazily, only for what some handler can run for. See [events-and-handlers.md](events-and-handlers.md#source).

**Standard library**: ordinary Kotlin formula providers (`Int.plus`, `sumOf`, units, `format`). See [formula-language.md](formula-language.md#standard-library).

**Start**: an entry that begins a chain, such as an event or a calendar moment. No link leads to it. It gives its own fields, and each top level `let` in its changes. See [events-and-handlers.md](events-and-handlers.md#starts-and-what-can-be-linked-to).

**Static entry**: an entry that declares data and is never triggered (`Variable`, `Definition`). See [stored-data.md](stored-data.md#variables).

**Step**: an entry that takes time inside an interaction, started by firing into a `StepEntry`, and an identity with a new id at each start. See [interactions.md](interactions.md#steps).

**`StepContext`**: member context of a running step that adds how long it has run. See [interactions.md](interactions.md#steps).

**`StepEntry`**: entry that takes time; firing into it starts a step. See [interactions.md](interactions.md#steps).

**`StepRules`**: the step's rules: `onClash`, `onRejoin`, `protected`, `giveUp`. Collapsed in the inspector, and `giveUp` hidden when the entry cannot queue. See [interactions.md](interactions.md#steps).

**`Stored`**: saved data with keys that say which one it is, removed when an identity among its keys ends. See [stored-data.md](stored-data.md#stored-values).

**`stored(default, requirements)`**: the one storage declaration both Kotlin `@Key` types and creator variables compile to. See [stored-data.md](stored-data.md#stored-values).

**Stored derive**: a `@Rule` with a `Stored` result that keeps a saved value in sync; an equal result writes nothing. See [stored-data.md](stored-data.md#derive-with-a-stored-result).

**Stored form**: what a `Var<T, C>` stores: `Value(value)` or `Formula(source, references)` (a template is stored as its string template expression), where each reference links a name in the text to its target resource. See [formula-language.md](formula-language.md#stored-form).

**Subject**: the identity an event is about, usually a protagonist. See [events-and-handlers.md](events-and-handlers.md#event).

**Subscribed event**: an event with a subscription type parameter (`Tick<S : TickSubscription>`) whose source only emits for subscriptions some handler can run for; a subscription is a Kotlin object that is a Typewriter type, or an entry type. See [events-and-handlers.md](events-and-handlers.md#subscribed-events).

**Suspending handler**: an after handler that suspends; it is cancelled when any value it resolved is removed, never on `Changed`. See [events-and-handlers.md](events-and-handlers.md#suspending-handlers).

## T

**`TakeSnapshot<H>`**: core event that runs when a hold starts and has no stored snapshot; its one handler returns the snapshot. See [interactions.md](interactions.md#snapshot-and-restore).

**`TeleportSource`**: source that turns Paper teleports into `Teleport`, ignoring the ones Typewriter makes itself. See [scenes.md](scenes.md#5-typewriters-own-moves).

**Template**: string template sugar where the expected type picks the `template` provider. See [formula-language.md](formula-language.md#text-templates).

**`TextSpan`**: a start and an end in UTF-16 units, used for formula references and diagnostic details. See [formula-language.md](formula-language.md#formula-checks).

**Thin copy**: a book copy that shares its decoded data with every other copy and owns only its key and the leaves rebound at load (formulas that read `book`, links). See [formula-language.md](formula-language.md#copies-at-publish).

**Threads**: there is no main thread; live access runs on the thread that owns the identity. See [events-and-handlers.md](events-and-handlers.md#threads).

**Tick pipeline**: how chains run: starts queue during a tick, and [equal starts](events-and-handlers.md#tick-pipeline) straight from an event a player actively causes count once, one worker runs them at tick end, world changes share one owner visit, and only `require` guards wait for the realm. See [events-and-handlers.md](events-and-handlers.md#tick-pipeline).

**`Tick<S : TickSubscription>`**: subscribed capability event for timed work; it accepts only after handlers. See [events-and-handlers.md](events-and-handlers.md#subscribed-events).

**`TrackedGraph`**: the shared query graph of inputs and memoized queries that records reads, cuts off early, and drives observers. See [formula-language.md](formula-language.md#interpreter).

**Trigger**: a start's handler: an ordinary handler on an event that begins a chain from an entry. See [events-and-handlers.md](events-and-handlers.md#firing-and-triggered).

**`TriggerAudienceEntry`**: audience entry with `onEnter`, `onExit`, and `fireOnJoin`; exit fires only on `because == Value`. See [live-data.md](live-data.md#audiences).

**Transaction function**: a Kotlin function with a `Transaction` context, the only way Kotlin writes a stored value; it runs on the engine as the prediction and on the realm as the decision. See [stored-data.md](stored-data.md#transaction-functions).

**`Triggerable`**: core trait for entries that a link may lead to, with `inputs` and a `condition`. Starts such as events are not. See [events-and-handlers.md](events-and-handlers.md#starts-and-what-can-be-linked-to).

**`Triggered<E>`**: the scope a handler on a fired step runs on: the engine builds it from a `TriggeredEvent<E>`, the chain's context and its own entry reader. It is a `Values<E>`, so its handler reads the entry's fields bare. See [events-and-handlers.md](events-and-handlers.md#firing-and-triggered).

**`TriggeredEvent<E>`**: event emitted per linked entry when a link fires, with the entry's resource, the entry, and the `identity` it runs for, the protagonist its link filled in; the chain's context travels beside it. Two equal ones in one tick count once only when both come straight from events the same player actively caused. See [events-and-handlers.md](events-and-handlers.md#firing-and-triggered).

**`Type`**: the value type of a type field; a `TypeUse` stored as `DataValue.type_use`, whose declarations sit on the resource's `types` list. `Var<Type, TypeScope>` holds a type picked or written as text. See [formula-language.md](formula-language.md#type-fields).

**Type checking**: local and bidirectional; the field pushes the expected type down and expressions infer up. See [formula-language.md](formula-language.md#type-checking).

**`TypeDefinition`**: describes a named type; its id is `declared` (Kotlin), `qualified` (builtins), `member` (a case without its own id, `member(owner, name)`) or `content` (`content(resource, key)`: a type a resource declares by its generated key, or in a use a field key meaning whatever that field holds, or a derived key naming what the resource's bind computes for a type parameter), with a revision. Structural types have none. See [formula-language.md](formula-language.md#members-and-providers).

**`TypeScope`**: formula context for type fields; pure values only, types in scope. See [formula-language.md](formula-language.md#formula-contexts).

**`TypeSelection`**: a resource's configured type as stored: its definition and the arguments a creator chose, keyed by parameter. A computed parameter is never stored; `CheckedCatalog.typeOf(owner, selection)` answers what the resource's values mean, `authoredTypeOf` what the creator's choices alone make. See [formula-language.md](formula-language.md#bind).

**`TypingSkipped`**: live value that marks when a protagonist skipped the typing of an option dialogue. See [dialogue.md](dialogue.md#4-what-the-option-dialogue-asks-for).

## U

**Union**: a closed record (`RecordForm.closed`) that lists its cases in order, narrowed with `is`, smart casts, and exhaustive `when`. An open record accepts any subtype that names it in `parents`, and `when` over it needs `else`. See [formula-language.md](formula-language.md#unions-and-errors).

**Update field**: a `Var<Changes, C>` field holding change lines that the entry applies. See [formula-language.md](formula-language.md#changes-fields).

## V

**`ValueAdmission`**: the structural fit of stored values to their type (misfits and completeness, `ValueAdmission.kt`); `FitOf` reports each misfit as a finding that blocks publish, on code and content records alike. See [formula-language.md](formula-language.md#bind).

**`value_location`**: the representation and `DataValue` variant for a place in authored content, the portable form of `BoundPath<T>`; named so it never reads as the Minecraft `Location`. See [panel-engine-communication.md](panel-engine-communication.md#two-way-editing).

**`ValueResult`**: designed for a client that knows only the catalog, not built. The result of converting portable JSON to a `DataValue`: `Valid` with the value, or `Invalid` with problems. See [authoring-writes.md](authoring-writes.md#kotlin-api).

**Values** (of a link): what a link fills in for the inputs of the entry it leads to, `protagonist` included. Each is a value or a formula, worked out only when the chain goes that way. See [events-and-handlers.md](events-and-handlers.md#inputs-and-values).

**`Var<T, C>`**: the one formula field kind, a closed record of `Value` (a plain value) and `Computed` (a formula); `T` decides what the text may be and `C` what it sees. See [formula-language.md](formula-language.md#vart-c-the-one-field-kind).

**`Variable<K, T>`**: creator declared stored data as a static entry: a name, keys that say which one it is, what it holds (one value or fields), and requirements. See [stored-data.md](stored-data.md#variables).

**`VariableContext<T>`**: core formula context of an entry or requirement about one variable, providing the `value` a change left, the `previous` one, and the variable's keys. See [stored-data.md](stored-data.md#reacting-to-a-variable).

**Variable Event**: event entry that runs on every change of one variable, on the realm, also with nobody online. It works for a variable of a player or of everyone; every other variable is designed, not built. See [stored-data.md](stored-data.md#reacting-to-a-variable).

**Version layer**: a part of an extension or engine with `since`, loaded on that Minecraft release and newer, holding only what changed. See [engines.md](engines.md#version-layers).

**Vacant session**, **vacancy**: a session its engine released when the protagonist left. It stays alive for the vacancy set per engine kind (about 10 seconds for Minecraft), so a server move or a rejoin takes it over and nothing it owns ends, but nobody holds it: nothing is sent to the engine the protagonist left, and `HoldersOf` skips it. Its entry still names the engine that left it. See [live-data.md](live-data.md#session).

**Variants**: different behaviour (Java chat versus a Bedrock form) picked by the step at start through a different stored value. See [interactions.md](interactions.md#variants).

**`Verdict`**: a decision phase result: `allow`, `deny`, `change`, or `pass`. See [events-and-handlers.md](events-and-handlers.md#verdicts).

## W

**`Wait`**: one member getting one cue ready; while a `Playhead` has any, the scene is paused. See [scenes.md](scenes.md#7-preparation-waits).

**`WaitDue`**: `Due` that releases a preparation wait as `TimedOut` after `waitAtMost`. See [scenes.md](scenes.md#7-preparation-waits).

**`WatchView`**: how a tab reads live values and picks: each open pane has one view on the panel engine, with values as `DataValue`. See [panel-engine-communication.md](panel-engine-communication.md) (question 15).

**`Watched<T>`**: the mirror of a watched formula, keyed by its field and subject; its `Changed` is a real change and is what formula starts use. See [live-data.md](live-data.md#formula-changes).

**`WatchedEntry`**: an entry with a formula a handler watches; the answer is kept for a player, so a roll in it stays and the creator is warned. See [formula-language.md](formula-language.md#time-and-randomness).

**`WatchFormula`**: realm subscription that streams diagnostics, type, completions, and hover per keystroke. Planned for node 2, not built. See [formula-language.md](formula-language.md#watchformula).

**Way out**, **`WayOut`**: an explicit way for the player to leave an interaction: a gesture (an audience child hold, such as the leash) or the `LeaveEntry` action. Replaces legacy interaction bounds. See [interactions.md](interactions.md#ways-out).

**`WireHandler`**: the one channel handler Typewriter adds to a pipeline; it answers wanted packets with a verdict and passes the rest through. See [packets.md](packets.md#4-the-wire-underneath).

**Wire verdict**: a verdict on a packet event; it may read only network safe data, never live traits. See [events-and-handlers.md](events-and-handlers.md#threads).

## X

**`XDraft`**: KSP generated content view of raw data that `dynamic()` runs over, where each field is a value, missing, or invalid. See [formula-language.md](formula-language.md#bind).

**`XFormulaProvider`**: KSP generated provider of formula members for one type. See [formula-language.md](formula-language.md#members-and-providers).

**`XMigrations`**: KSP generated per content type hook `fun XMigrationScope.migrate()`, live on the realm, comparing `old` and `new`. See [migrations.md](migrations.md#the-xmigrations-hook).

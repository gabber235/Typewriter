# Stored data

Stored data is everything Typewriter saves about the world of a realm: quest stages, coins, reputation, a running step, owed rewards, durable timers. There is one storage concept, `Stored`. It is the stored value from [the data storage vision](../vision/data-storage.md) with keys that decide what it is about and how long it lives.

This file covers identities, stored values and their keys, change operations, transactions, creator variables and their requirements, `Due`, offline changes, and derives with a `Stored` result. For how handlers receive stored values as parameters, see [events-and-handlers.md](events-and-handlers.md). For live values that are never saved, see [live-data.md](live-data.md). For the formula language that reads and changes stored data, see [formula-language.md](formula-language.md). For type changes of stored data, see [migrations.md](migrations.md).

## Identity

An identity is something stored data can be about, and that can end. A creator makes identities of their own with a [variable that holds fields](#one-value-or-the-thing).

| Identity | What it is |
| --- | --- |
| `Protagonist` | The engine neutral person: a Minecraft player, also the panel user. Owns stored data. Its id is the account it comes from, `Protagonist(PrincipalId("minecraft", <uuid>))` or `Protagonist(PrincipalId("user", <user id>))`, so an engine knows it at join without asking the realm. |
| `Step` | One running step of an interaction. |
| `Interaction` | The running group of steps (see [interactions.md](interactions.md)). |
| `Holder` | An identity that can run a step: `Protagonist`, `Session`, or `Engine`. How an interaction behaves for several players is [settled](interactions.md#several-players-in-one-interaction). How that is built, also what its holder is, is part of the new design. |
| `Session` | One connection of a protagonist (see [live-data.md](live-data.md)). |
| `Engine` | One engine, by its stable topology engine id; survives restarts and ends when the engine leaves the topology (see [live-data.md](live-data.md#session)). |
| An entry type (`NpcEntry`) | A published entry: a `ResourceIdentity<NpcEntry>` field in a runtime value (stored data, live values, events) is that entry's identity, stored as its `ResourceId` plus its instance path, read as the current published version, and ended when the entry is unpublished. Authored fields keep `Ref<Contract.Side, T>`; KSP rejects a `Resource` typed field in an authored type. |
| `BoundPath<T>` | A place in authored content: an entry plus a path through fields, list items, and map rows, in its portable `value_location` form. Reads the current published value. Only the location is its identity. |
| A variable's own type (`Party`, `Expedition`) | One thing a variable with fields holds, by the variable and its keys. It ends when it is [dropped](#drop), or with a thing in its keys. |
| An extension's own (`Island`) | Something an extension owns, such as an island of another plugin: `data class Island(val id: UUID) : Identity`. Only the extension can end it. |
| A use of a book (`Gate`) | One [use](book-composition.md#a-use) of a reusable book. The path of uses is part of the identity of each [copy](book-composition.md#publishing), and what a copy saves is kept under it. It ends when the use is deleted. |

`Identity` is a catalog parent type. Every type above has it as a parent, so the catalog, KSP, and realm admission can all ask "is this an identity?" the same way. Built today: `Protagonist`, `Session`, `Engine`, and an entry (`ResourceIdentity`). Built and not merged: what a variable with fields holds, such as `Party`. `Step`, `Interaction` and `Holder` belong to the interactions, which are being designed again, so do not build from them. The others are designed and not built.

### Identities end

Every identity has a lifetime:

- A step or interaction ends when it finishes.
- A session ends when it stays vacant, held by no engine, for longer than the vacancy of its engine kind.
- An identity defined by an entry ends when that entry is removed by a publication.
- A thing a variable holds ends when it is [dropped](#drop), or when its variable is removed by a publication.
- An identity ends when a declared owner inside it ends, so an `Expedition` ends with the `Party` in its keys.
- A `BoundPath` ends when its place is gone, for example when its list item is removed.

Owners such as steps and interactions carry a generation. An event addressed to a step whose generation has finished is dropped, and a stale write from a finished step is dropped by the same check.

## Stored values

Each stored declaration describes these parts.

- `name`: the storage name.
- `keys`: a record whose fields say which one it is.
- `value`: the record or type of the data itself.
- `default`: the value a reader sees when nothing is stored.

Being a key is a property of the storage declaration, not of a type. The same type can be a key in one declaration and plain data in another, so the type catalog needs no key marker.

### Kotlin form

In extension code a stored value is a Kotlin type with `@Key` fields. KSP generates the key bindings and a typed address. The realm uses the same place representation for extensions and creator variables.

```kotlin
// About one protagonist and one NPC entry.
data class Reputation(
    @Key val protagonist: Protagonist,
    @Key val npc: ResourceIdentity<NpcEntry>,
    val value: Int,
) : Stored

// Symmetric: order free, any size.
data class Friendship(@Key val pair: Set<Protagonist>, val level: Int) : Stored

// Ordered: two keys of one kind, each with its own meaning.
data class Debt(@Key val from: Protagonist, @Key val to: Protagonist, val amount: Int) : Stored

// One moment about a running step, removed with the step.
data class Skipped(@Key val step: Step, val at: Instant) : Stored
```

A persisted record uses the stable type id from `@TypewriterType`.

### Keys

| Keys | Meaning |
| --- | --- |
| No key | Global: one value for the whole realm. Another book still needs an [import](#in-another-book) to use it. |
| One key | About one identity (`Skipped` on a `Step`). |
| Several keys | About several things, ordered (`Debt(from, to)`). |
| `Set<I>` key | Symmetric (`Friendship(pair)`): order free, any size, filled from all event fields of that kind, stored sorted. |

A key is a name and a type. It is one of:

| Key | Example | When it ends |
| --- | --- | --- |
| An identity. In Kotlin also a `Set` of one | `protagonist: Protagonist`, `club: Party` | The value goes with it |
| `Id` | `id: Id` | Never by itself. Typewriter fills it, see [Making one](#making-one) |
| Any other value that stays the same for ever, such as text, a whole number, a world, or a choice from a list the creator made | `name: String`, `world: World` | Never |

A key must stay the same value for ever, so a number with a fraction, a list, an item, or a record that holds one of those is refused. KSP refuses such a Kotlin type at build time, and the realm reports it on a variable. A record or a choice that holds an identity is refused too, since nothing would find its rows when that identity ends: make the identity a key of its own. KSP accepts identities only, so the other keys are for variables.

- **Text** is kept exactly, so `Red` and `red` are two keys. More than 256 characters is refused.
- **Names are never stored.** A row knows its only key by a fixed role, each of several by the id of its list item, and a choice by its id. So renaming a variable, a key or a choice keeps what is stored, and so does changing the order of the keys.
- **Adding or removing a key**, or giving it another type, reads other rows. The old rows stay, and are found again when that change is undone. One of several keys that is removed and made again by hand is a new key, so it does not find them. An old row cannot refuse anything: when the party it points to is dropped, it is emptied without asking its requirements, since no formula can reach it to solve that.

### Owners and lifetime

The identities among the keys are the owners. A stored value is removed automatically when any of them ends. A step's marker disappears with the step; a value keyed by a session disappears when the session ends; a value keyed by an entry disappears when that entry is unpublished. Nothing can leak after a crash, a server move, or a hot publish.

A stored value with no identity among its keys has no owner. Without keys it is global. It stays until something clears or drops it.

Stored values carry no time limit of their own. A value that ends stores its end. Work at a moment uses [durable occurrences](node-7.md#durable-occurrences) or [`Due`](#due).

### Purging a subject

Purging is deleting. Setting a player back to the start while they stay is a [reset](#resetting-a-player), which checks requirements. The realm offers both through one method, with the kind that is asked for.

The realm offers one operation that removes every stored value keyed by a subject (a protagonist, or any identity), including pending rows and `Due` timers, as one transaction (decided 2026-11-07 for [game verification](game-verification/README.md#obligations-on-typewriter)). It fires `Removed` for each value like any clear. It is general, not a test feature: an operator deleting a player's data uses it too.

The game verification framework wipes the same player before every requirement, so a requirement meets Typewriter as a player who never played. A wipe that lists kinds by hand leaks the kinds it forgot: in a prototype, clearing only the plugin's store, chat, inventory, effects and position left 11 of 17 kinds of player state behind. So the purge walks the subject's keys instead of a list. The engine clears its live state for the player on the same signal ([live-data.md](live-data.md#wiping-a-protagonist)).

### Resetting a player

A reset sets every stored value of a player back to its default, which is not stored, and empties what points to that player. The player stays known. It checks requirements like any write, since a reset must not leave data that is invalid (decided 2026-12-29). Built and not merged. The panel does not offer it yet.

When a requirement refuses any part of it, the whole reset is blocked by default. Nothing changes, and the answer names what blocks it. Whoever resets can then choose to go on anyway (decided 2026-12-29). What blocks it is exactly what stays when it goes on. The table shows a reset that goes on.

| Alice is reset | After it |
| --- | --- |
| `coins` holds 40, without a requirement | The default |
| `xp` requires `value >= previous` | Her XP stays |
| Alice leads party Red, without a requirement on `leader` | Red has no leader |
| The same, and Red requires `value.leader != null` | Alice still leads Red |

- In a reset that goes on, what a requirement refuses keeps its value, and the rest is reset in the same transaction (decided 2026-12-29). The answer names what stayed and why, so that the panel can show it.
- The result is judged as a whole, with the values that stayed in place. What the requirement of such a value reads stays too when it would fail without it. When that cannot be made to hold, nothing is reset.
- A requirement that did not hold before the reset keeps nothing.
- A value that stays still waits for its moments. A moment that passed right before the reset, and that the realm did not handle yet, is lost with the other pending work.
- A thing that goes with the player stays when what points to it may not be emptied, so nothing points to a thing that is gone.
- Data in fields follows the same rule as one value. `stats(alice)` starts again with its defaults, so its requirements are checked, and when one refuses, all its fields stay. A thing with an `Id`, such as her pet, ends, so its own requirements are not checked, as with a [`drop`](#drop).
- Deleting a player checks nothing and always works. A deleted player who is online can store nothing until they connect again.
- A wipe is for game verification only. It removes everything like a delete and checks nothing, and the player can go on at once.

### Lifecycle events

Every stored value, whether written by a derive, by a step, or by code, emits:

| Event | When |
| --- | --- |
| `Added<T>` | A value appears for a set of keys, or a live handler starts tracking one (`because`). |
| `Changed<T>(old, new)` | The value at those keys changes. |
| `Removed<T>` | The value is removed (cleared, or a key identity ended), or a live handler stops tracking it (`because`). |

`Changed<T>` also works on a storage declaration: `Changed<Reputation>`. A creator variable is followed with a [Variable Event](#reacting-to-a-variable), not with a Kotlin handler. `Changed` handlers run after the commit of the transaction that caused the change. `because` is defined in [live-data.md](live-data.md#added-changed-removed-and-because).

### Reading

Handlers take a stored type as a parameter; the keys are filled from the event (see [events-and-handlers.md](events-and-handlers.md)). A nullable parameter is optional.

```kotlin
@Rule
suspend fun Elapsed<Wage>.payInto(wallet: Wallet): Write? = if (due.coins == 0) null else FillWallet(wallet.player, due.coins)
```

Kotlin reads a `Settable` only inside a [transaction function](#transaction-functions) (decided 2026-11-04). A `get()` anywhere else does not compile, so a handler cannot read a value and write it back by accident. Kotlin cannot see where a plain value came from, so `Set(event.new + 1).attempt()` with a value from an event or parameter still compiles.

Formulas read a creator variable by its name, and every row of it with [`.all`](#who-is-in-it). Designed and not built: reading a Kotlin `Stored` type in a formula. In Kotlin, each `Stored` type gets a generated accessor that takes its keys and gives a `Settable` of the whole record:

```kotlin
reputation(protagonist, npc): Settable<Reputation>
```

In formula text a key that is left out is filled by name and type, so a dialogue line reads `reputation` and a changes field writes `reputation += 5`. Giving one is the dot or a call: `alice.reputation(smith)`, `reputation(alice, smith)` ([formula-language.md](formula-language.md#one-way-to-call)). Both are built and not merged for a variable. When a key cannot be filled from scope, the realm reports it on the field.

Stored values are indexed per type, so finding every value of a type, or every value for one key, costs about the number of values found.

### Where values live at runtime

The guideline is **store moments, not counters**: `startedAt`, `skippedAt`. Steps then rarely write, and a restarted step is a real resume.

All stored data is owned by the realm, also the values of a running step, and every write is a transaction (decided 2026-11-03). Workers evaluate writes concurrently. The realm atomically validates expected values, owner lifetimes and publication before committing each decision. A conflict retries the computation on the realm. Fast changing state that needs no saving lives in a `Runtime`. Engines tell the realm which stored keys they currently demand and receive `Changed<T>` pushes in commit order on their own subject (see [live-data.md](live-data.md#lost-pushes)).

Stored data and `Due` are never put on NATS streams: they need transactions and exactly once delivery, which the realm owns.

### How much a row takes

Decided and built 2027-01-01, after the three reports of one server took 6 MB in the changes that wait, and the database refused to give them: SurrealDB takes no answer of TiKV over 4 MB, and reads up to a thousand rows in one answer, whatever limit it was asked for.

- **A change names the row, not its value.** Whoever hears of it reads the row as it is by then, and a later change is one of its own. Only where someone acts on that very change does it keep what the row was and became: a variable an event follows, a declaration with a Kotlin handler, and which run of a server is on.
- **What an answer was computed from** is kept as a hash of each value, since it only has to tell whether that changed.
- **A stored value says each type once** and points to it by number. An item ID that only counts where the item is, as every list from code has, is left out and comes back when it is read. The types stay with the value, so an old row can still be read once a type changes.
- **Long text stands beside its row** in parts, so a list of rows does not grow with what they hold. Only what finds a row is always in it: the names of what it points to, belongs to or was computed from.
- **Background work that fails holds up nothing else.** Each kind of it runs on its own, and the log names the one that failed.
- **Facts are said once.** A report holds what its rows have in common one time, such as the blocks that many tags share, and its facts give each row in full.

## Change operations

Stored data changes through the operations below. Each one reads the value, works out the new one and sets it inside a transaction. The realm stores the result only when everything the transaction read is still the same, and otherwise evaluates it again on the fresh values. This also works when no engine is running.

| Operation | Applies to | Effect |
| --- | --- | --- |
| `set` | any | Replace; the last write wins. |
| `add` | numbers | Add an amount; concurrent adds both count. |
| `multiply` | numbers | Multiply by a factor. |
| `max`, `min` | comparable | Keep the larger or smaller (`best_time.lowerTo(t)`). |
| `setIfAbsent` | any | Set only when nothing is stored (`first_met ?= now`). |
| `append`, `remove` | lists, sets | Add or remove one element. |
| `addAll`, `removeAll` | lists, sets | Bulk variants. |
| `put`, `remove(key)` | maps | Set or remove one key of a map. |
| `clear` | any | Remove the value. |
| `require(condition, message)` | guard | Checked at commit; when false the whole transaction fails, with the optional message. |

An operation can target a path inside a value: `stats.kills += 1`, `notes[npc] = "met"`. A formula writes one field of a [variable with fields](#one-value-or-the-thing), or a whole value.

There is no general `update { old -> new }`, no bounded add, no list insert or move, and no toggle. The check on what was read is what fixes the legacy lost update: when two engines add coins at once, the second addition is worked out again, so both count.

### Operators are providers

Formula operators are plain provider functions in the standard library (decided 2026-11-04). They need the `WriteContext` and set the new value in it, so an assignment in a pure field is an error because no `WriteContext` is in scope:

```kotlin
context(_: WriteContext)
operator fun Settable<Int>.plusAssign(amount: Int) = set((get() ?: 0) + amount)
```

`+=`, `-=` and `*=` read the value, work out the new one and set it. `=` sets it, and `?=` sets it only when nothing is in it. A field that was emptied counts as nothing too, so after the leader of a club is deleted, `club.leader ?= protagonist` gives it a new one (decided 2026-12-29).

### Changes fields

An update field has the type `Var<Changes, C>`. Its syntax (change lines, their order, purity) is in [formula-language.md](formula-language.md#changes-fields). Reading it captures the resource, instance path, field path and typed context values. The entry submits it through `attempt()`. The realm checks context names and types against the current publication and resolves stored references again on every attempt. The clock is fixed when the realm receives the submission.

## Transactions

`Changes` are committed with `attempt()`. One call is one transaction: all of its operations commit, or none do.

```kotlin
entry.complete()
```

An action calls `complete()`, which applies the changes and then follows the links, so the next entry sees the changes (see [events-and-handlers.md](events-and-handlers.md)). Extra update fields, such as a dialogue option's changes, are applied the same way: `option.changes().attempt()`.

The engine predicts and the realm decides (decided 2026-11-04):

1. The engine evaluates the changes formula against its local view and applies the result there, so the next entry reads it.
2. The engine captures live inputs once and syncs admitted work to a bounded outbox. The engine epoch and sequence identify the same submission across retries and restarts. Its `run`, made at the capture, is what its random choices come from.
3. Realm workers evaluate against the current publication. The short database transaction validates the expected values, absence, membership, publication and owner lifetimes before recording either decision. A submission names the lifetimes of the owners it knew. It may also reach an owner that is found only while it runs, as in `victim.coins`, when the lifetime of that owner began at or before the last realm change the engine had seen. A submission and each batch of the stream carry the number of that change (built, not merged). Success commits the values and the work they invalidate together.
4. A conflict retries on the realm with fresh stored values and the original captures. A duplicate returns its recorded decision. A lost reply leaves the result uncertain until recovered.

A transaction fails as a whole when a `require` guard is false, or when evaluating the formula throws (a provider error, the recursion limit). A failed transaction applies nothing. `Changed<T>` handlers run only after a successful commit.

### Transaction functions

Decided 2026-11-04. Kotlin writes a stored value only inside a transaction function, also for a single operation. The write operations need the `WriteContext`, so a write anywhere else does not compile. Codegen generates the call a handler uses, and the same function runs on the engine as the prediction and on the realm as the decision.

```kotlin
data class Coins(@Key val protagonist: Protagonist, val value: Int) : Stored

@Transaction
context(tx: WriteContext)
fun addCoins(protagonist: Protagonist, amount: Int) {
    val purse = coins(protagonist)
    purse.set(Coins(protagonist, (purse.get()?.value ?: 0) + amount))
}
```

`require` exists only on `GuardedTransaction`, a capability declared in the context parameter list. KSP reads the signature, so a guard cannot hide in a function body. A guarded function can call a plain one; a plain one cannot call a guarded one. For a guarded function, the generated `attempt()` always waits. The text checker treats a formula as guarded when it contains `require` or calls a guarded function.

```kotlin
@Transaction
context(tx: GuardedTransaction)
fun pay(protagonist: Protagonist, price: Int) {
    val purse = coins(protagonist)
    val held = purse.get()?.value ?: 0
    tx.require(held >= price, "Too poor")
    purse.set(Coins(protagonist, held - price))
}

when (val paid = Pay(protagonist, 10).ensure()) {
    Committed -> give(sword)
    is Refused -> player.sendMessage(paid.message)
}
```

A [requirement](#requirements) on a variable makes every write to that variable guarded, also when the writer has no `require`. The text checker sees this from the variables a field writes. Kotlin code is compiled before a creator adds a requirement, so the engine asks the current publication at each submission (`ExecutionValues.canRefuse`), from the variables the call was given, also when the prediction skipped that branch ([node-7.md](node-7.md#one-variable-one-final-check)).

An entry with links has `refused` links, which the chain follows when its changes are refused (decided 2026-11-04).

An ordinary `attempt()` returns an `Attempt`. It can return `Local` after durable admission. Call `await()` on any attempt to get its decision. Both `ensure()` and a guarded `attempt()` return a `Decision`, either `Committed` or `Refused(message)`. Only the realm can confirm a commit. Kotlin checks for ignored results.

Kotlin reaches a creator variable only as an argument, never by looking one up (decided 2026-11-04), and stored types declared in Kotlin have no authored requirements. So the guard is known from the signature and the arguments, without running the function or depending on which branch it takes.

```kotlin
@Transaction
context(tx: WriteContext)
fun addTo(variable: ResourceIdentity<Variable<Protagonist, Int>>, protagonist: Protagonist, amount: Int) {
    variableValue(variable, protagonist) += amount
}

AddTo(variable, protagonist, 5).attempt()
```

### Which fields are guarded

The engine derives this from the publication it runs:

```kotlin
fun guarded(field): Boolean =
    check(field).hasRequire
        || check(field).calls.any { it.guarded }
        || writes(field).any { guardedVariable(it) }

fun guardedVariable(variable): Boolean = requirements(variable).isNotEmpty()
```

An edit reruns only what read the change, so adding a requirement reaches every field that writes that variable, on any page.

Designed, not built: the panel gets the answers from the realm through a subscription per page, and shows the `refused` row (under `changes` in the inspector) and port (on the graph node) only when the field is guarded. When the guard goes away but `refused` links remain, the row stays with a warning, so no links silently disappear. Today the row and port always show.

With a link on `refused`, the link wins and the next entry can read `refusal.message`. With no link stored, the message goes to the entry's own `protagonist`. Without one it is only in the event history. An entry whose refused links are all closed by a condition stays silent.

KSP generates a portable call record for each `@Transaction`. A `WriteContext` parameter generates a `Write`. A `GuardedTransaction` parameter generates a `GuardedWrite`.

### Who waits for a commit

An engine durably records an unguarded write and installs its prediction before returning `Local`. A linked action can read that prediction immediately. Guarded calls and `ensure()` wait for the realm. A guarded call still waiting for dispatch is withdrawn if its chain ends. Once sent, the operation must recover its decision even if the caller disappears.

The outbox admits up to 1024 records or 16 MiB of payload, whichever fills first. Admission waits for space. A restart replays undecided records with the same engine, epoch and sequence. A lost reply leaves the result unknown until recovery. The engine retains a successful prediction until a committed snapshot or update covers its sequence. A refused operation leaves the prediction immediately. The next view evaluates outstanding operations in order over the confirmed rows.

The caller chooses whether to wait when submitting. The realm uses the publication current at evaluation and validates that choice again on commit. If the creator added a guard in the meantime, the realm can refuse the write. An already advanced chain stays advanced. The handle still resolves and the engine corrects its view.

The realm evaluates independent operations concurrently and retries conflicts locally. Even an addition can depend on other values. A chain of competing proposals can read the proposed results of its predecessors. The database validates each one in order against observed values, absence, membership, owner lifetimes, publication and sequence. A conflict invalidates the remaining proposals. Only accepted changes emit events. Extension functions run outside database admission.

The engine counts a pending submission against its subjects through decision recovery. The receiver records the decision and dependent work before acknowledging it. A future timer does not keep a player drain open.

## Variables

A **Variable** is creator declared data on a static page. It is the one way for a creator to store something, whether that is a player's coins, a party with a bank, or a faction. There is no separate group. Accepted 2026-12-27; what is built is under [Variables: what is built](#variables-what-is-built).

- **Keys** say which one it is: none for one that everyone shares, or the [keys above](#keys).
- **Holds** says what is in it: **one value** of a type with a default, or **fields**, each with a type and a default. The list of fields may be empty, for a thing that only has to exist.

| Name | Keys | Holds | Written |
| --- | --- | --- | --- |
| `world_boss_kills` | none | `Int = 0` | `world_boss_kills += 1` |
| `coins` | `protagonist: Protagonist` | `Int = 0` | `coins += 5`, `victim.coins += 5` |
| `mood` | `npc: NpcEntry`, `protagonist: Protagonist` | `Mood = Neutral` | `smith.mood = Happy` |
| `rank` | `guild: Guild`, `protagonist: Protagonist` | `Rank?` | `guild.rank(alice) = Officer` |
| `stats` | `protagonist: Protagonist` | fields `kills`, `deaths` | `stats.kills += 1` |
| `Faction` | `name: String` | field `war_points` | `Faction("Red").war_points += 1` |
| `Party` | `id: Id` | fields `title`, `leader: Protagonist?`, `bank`, `kills` | `let club = Party(title = "Red")` |
| `Expedition` | `club: Party`, `id: Id` | field `lives` | `let trip = Expedition(club = club)` |

Variables are for data. Anything computed is a formula function instead: `protagonist.inventory.count(item)` needs no variable.

`Variable<K, T>` carries the name, the keys `K`, what it holds `T`, and a published default. What it holds is `OneValue` or `Fields`, in the field `holds`. The dynamic provider calls `stored(VariableFields.holds)`, and the published export retains that address. Reading a variable reads the row for its keys and falls back to the default on absence. A row with fields keeps only the fields that were written, each by the id of its list item, so a field can be renamed and a new default reaches every field nobody wrote. Clearing removes the row. A pending read waits for an answer before choosing a default. Kotlin code can use `variableValue(variable, protagonist)` to address the same row. Storage uses the variable entry id, so a rename preserves the address. Even a global variable requires a runtime view, so authoring checks its type without evaluating its current value.

### One value or the thing

**One value gives the value. Fields give the thing.**

```
let c = alice.coins       // the number 120
alice.coins += 5          // c is still 120

if let club = alice.party {
    club.bank += 50       // the bank of that party
}
```

The `if let` is there because Alice may be in no party.

- The name of a variable with fields is also a type. That is how a player points to a party: `party`, keyed by `protagonist`, holds a `Party?`.
- Keys never change. Fields change one at a time: `club.bank = 0`. They are never replaced all at once, so `alice.stats = bob.stats` is an error.
- A field always needs its dot: `club.bank`, never only `bank`. A key is read the same way, as in `trip.club.title`, and can never be written.
- To remember an old number, keep the number: `let k = alice.stats.kills`.
- Turning one value into fields changes what the name means, so the editor lists each formula that must change.
- Two variables cannot be each other's key. The realm refuses the edit that closes such a circle. A field with the same name as a variable that has the thing as its first key is an error, since `club.bank` could then mean both.

### Making one

With an `Id` among the keys, a call makes a new one. Without it, the same keys are always the same one.

```
let club = Party(title = "Red", leader = protagonist)
let trip = Expedition(club = club)
```

- Typewriter fills the `Id`. The other keys must be given, any field may be given, and the rest gets its default.
- A call that makes something never fills a key from the chain, so the line shows what is made and for whom.
- Making is a change, so it stands only in a [`Changes` field](formula-language.md#changes-fields).
- An `Id` key needs fields. One thing per party needs no `Id`: a variable `base` with the key `club: Party` is `club.base.level`.
- The `Id` follows from the write's id and its place in the write, so the engine's prediction and the realm's decision make the same one.

### Who is in it

Store it once, at the player, and ask for the other direction. `.all` lists every stored row of a variable, each with its key names and `value`:

```
party.all.filter { it.value == club }.map { it.protagonist }     // the body of a Definition `members(club: Party)`
club.members.size
coins.all.sortedByDescending { it.value }.take(10)
Party.all.filter { it.bank > 100 }                              // with fields, each row is the thing itself
```

- A `filter` with `==` on a key or the value fetches only those rows, also as one part of an `and`. Any other reads them all, and the editor says so. For the value that works for a thing, another identity, text, a whole number, yes or no, and a choice. A field of a thing is stored inside it, so `Party.all.filter { it.bank == 100 }` reads them all.
- Reading them all takes about 1 ms for each row, measured in memory: a write whose requirement reads `joined.all` without a `filter` took 9.2 s with 10,000 rows. With a `filter` on the value it took 23 ms.
- `.all` is always every row, never those of one player. A row from before the variable had its present keys is left out.
- In a change, the rows are as the lines above it leave them.
- A key cannot be called `value` or `previous`, since a row, a requirement and an event use those names for what is kept.
- With an `Id`, a row exists from when it is made until it is dropped. Without one, from its first write until it is emptied or dropped.
- Something between two players, such as a friendship, can be a variable with an `Id` and the fields `first` and `second`. A set of identities as one key is for Kotlin only: on a variable it is a finding. Whether a creator gets that key is open.
- One party per player follows from the keys: one value cannot be two parties. Several guilds per player is `rank`, with both as keys.

### `drop`

`club.drop()` ends a thing. It is an ordinary function for `Changes`, so `drop(club)` and `alice.party?.drop()` mean what they look like. In the same transaction:

1. **Its fields go.**
2. **What has it as a key goes**, with its own data, and so on. Also variables of extensions.
3. **What points to it is emptied.** A value that holds it becomes empty, and a list loses it.

- What can point to a dropped thing must be able to be empty, so it is a `Party?` or a list. The editor asks for this.
- An emptied value is a change: its requirements are checked, with a `previous` that is empty too, and a variable event on `party` runs for each member. One that does not hold refuses the whole drop with its message, so `value != null` on `party` keeps a party from being dropped while somebody is in it (decided 2026-12-27). Deleting a player passes requirements, so it always works; a [reset](#resetting-a-player) does not pass them. The data that went away starts nothing.
- With an `Id` the thing is gone for ever. Without one, it starts again with its defaults and can be used on the next line: after `alice.stats.drop()` her kills are 0.
- It is for variables with fields. For one value, write the value: `coins = 0`. A player or an island is only ended by what owns it, with the same three steps.
- A bank goes with its party. Pay it out first, or `require(club.bank == 0, "Empty the bank first")`.

### What is dropped leaves the chain

A thing without an `Id` that is dropped itself does not leave, since it starts again with its defaults. When a thing in its keys was dropped, it leaves as well, with or without an `Id`.

| When | What `club` is afterwards | What a creator sees |
| --- | --- | --- |
| Always dropped by this entry | Gone | An error on a link that still uses it: club was dropped in Disband |
| Maybe dropped, inside an `if` | `Party?` | It may be empty, like any `Party?` |
| Dropped by somebody else while the chain is on its way | Gone | An entry that needs it does not run. The trace shows which entry was skipped and which dropped it (the second is not built). The ways beside it go on |

A line in the same `Changes` that uses the thing after its drop is an error. When that only shows while running, because two names meant the same party, the whole change is refused. Keep what is still needed with a [`let`](formula-language.md#changes-fields), then drop. The editor finds a drop by the name the thing has in that entry. One dropped by another name, or inside a list, is only found while running. An extension's entry says what it takes away, next to what it gives (not built, since Kotlin code cannot drop a thing yet).

### Reading as something else for a while

An [Override](overrides.md) makes a variable read as another value while a formula is true, without saving anything. `coins.saved`, `coins.current` and `coins.overridden` give each side. Just `coins` is the current value, except in `Changes` and requirements, where it is the saved one.

### In another book

A book can use a variable of another book only when it imports that book (decided 2026-12-28). There is no use that goes around it:

| Use | Example |
| --- | --- |
| Reading or changing it | the `coins` of an Economy book, in a formula, a condition, a requirement or `changes` |
| As a type | an input, a field or a key of type `Party?` |
| Making one or dropping one | `Party(title = "Red")`, `drop(club)` |
| Selecting it in a field | the variable of a Variable Event or a Deadline Event |

- **The value stays one.** An import gives the use of a variable, never a copy. Every book that imports Economy sees the same coins.
- **Also behind a dot.** When a `Party` has a field `guild: Guild?` and `Guild` is in a third book, `club.guild.bank` needs an import of that book too.
- **The examples in this record are about one book**, unless they say otherwise.
- **How an imported name is written** and what an import brings along belong to [imports](book-composition.md#imports).

### Variables: what is built

What is merged and what waits in a pull request is told in [build-graph.md](build-graph.md). In V1: a variable for everyone, a player, an entry or several identities, with any type as one value, its default, requirements that read `value` and `previous`, and the variable, deadline and calendar events. Variable and deadline events work for a variable of a player or of everyone; any other is a `variable_event_key` finding. Their links get the `protagonist` and not yet `value` and `previous`. Everything else in this section is designed and not built, except what is named as built and not merged below:

- **Ending what a publication removes** is the rule above, but the realm does not do it yet. That is the identity of an entry that is unpublished, and the things of a variable that is removed. Their rows stay stored.

Built and not merged:

- **Fields**, their editor in the panel, reading and writing one of them, and requirements that judge them together, as in `value.kills >= previous.kills`.
- **The variable as a type** in a formula, in what another variable holds, and as a key, as in `rank(club, alice)`. It does not look at the fields, so a guild can point to a guild.
- **[Making](#making-one) and [`drop`](#drop)** in a change. Each stored row keeps what its value points to, found by the type when it is written. The change that ends a thing empties every row of a variable with a requirement, and at most 500 others. The rest reads as empty at once and is cleaned up after it, and each of those is a change of its own for the events that follow it.
- **[`.all`](#who-is-in-it) on a variable**, fetching only the rows a `filter` needs, and [`follow`](formula-language.md#standard-library).
- **[Requirements](#requirements) that read keys and other variables**, checked on what the whole write leaves.
- **[Events](#reacting-to-a-variable) for every variable**, which give their links its keys, `value` and `previous`, and a [`let`](formula-language.md#changes-fields) that goes on to the links.
- **[What is dropped leaves the chain](#what-is-dropped-leaves-the-chain)**, except that the trace does not say yet which entry dropped it.
- **The choice of a variable as a type in the panel.** The type picker offers every variable with fields and every definition that holds a type, by the names a formula there can use. The realm gives them. The type is stored by id, so its name follows a rename.
- **[Resetting a player](#resetting-a-player)** with requirements, and the wipe for game verification.
- **Text, whole number, world and choice keys**, any number of them, given in a call or left out. A change finds a row while it runs, from any value that can be a key, as in `victim.coins += 5` and `players.forEach { it.coins += 25 }`. V1 has one row for each variable, found before the body.

### Reacting to a variable

A `VariableEventEntry` selects a variable and runs its changes on the realm for every change of it, also when no engine watches. It works for every variable and gives its keys by name, `value` and `previous` to its links (built, not merged; V1 follows only a variable of a player or of everyone, and gives the links the `protagonist` alone). With fields, `value` is the thing itself and `previous` its fields as they were:

```text
variable   kills
condition  previous < 100 and value >= 100
changes    trophies += 1
triggers   Praise
```

- **Nothing is missed.** The write that changes the variable names the entries that follow it, in the same commit. A hundred kills reached for a moment still earns the trophy, from the `value` and `previous` of that change. An entry published later never sees it. One removed before it ran does not run.
- **What counts as a change.** The row became different. A clear counts, also when it reads the same as the default before it. Writing what the row already holds does not. Data that goes away because its player was reset or its thing was dropped is not a change, and ends what earlier changes still had to start. A value that is emptied because what it pointed to was dropped is one, and its `previous` is empty too.
- **With fields**, only a change of a field its condition reads starts it. Without a condition, or with one that asks about the thing as a whole, every field does. The condition reads the fields as that change left them, and the changes write the thing as it is by then.
- **A side without a row** is the default as it read at the change, so a new default published before the event runs changes nothing.
- **Once.** Its changes commit together with the end of their work, so they are made once whichever realm runs them. Refused changes keep their reason ([node-7.md](node-7.md#durable-occurrences)) and are not tried again.
- **Other values** are read as they are when it runs, not as they were at the change.
- **The book** decides for the player when it runs. A variable without a player has nobody to ask, so its event runs whatever the book says. With two players among the keys, such as `debt(from, to)`, the protagonist that each link fills in decides for the entry behind it, as in [any chain](events-and-handlers.md#firing-and-triggered).
- **Links** start on the engine that holds the player, after its reads see what the changes wrote, and nowhere when the player is not there. They are told once, with the rows the engine [follows](#where-values-live-at-runtime). What reaches an engine while it renews that follow waits for the rows that cover it. What was sent while it was disconnected is lost. Without a player among the keys the links start once, on the [server the event names](#which-server), and that start is stored together with the change. The links give a `protagonist` only when a key has that name, and otherwise each key goes by its own name, as `from` and `to`. Each change starts them on its own, also when several come in one tick (decided 2026-12-28, built and not merged). A refusal starts the refused links.
- **What starts it** is a choice, [Runs When](overrides.md#events): it reads differently, a save changes it, an override begins, or an override ends. For a save, `value` and `previous` are the saved value. For the other three they are what the variable reads as, and a save that reads the same as before does not start the first.

A creator is told while writing when an event cannot work: it reads something its variable does not give, such as a `protagonist` when no key is called that, or its changes lead back to what starts it. With fields those are the fields its condition reads, so an event on `kills` may write `trophies` of the same thing.

### Waiting for a moment in a variable

A `DeadlineEventEntry` selects a variable, reads a moment from its value, and runs its changes on the realm once that moment has passed, also when no engine watches:

```text
variable   order
deadline   if (value.stage == Forging) value.period.end else null
changes    order = Order(order.period, Ready)
triggers   Finished
```

- **The value says when.** The deadline reads `value` alone, so it moves only when the value or the published event does. Null, or no stored value, waits for nothing. A write whose deadline cannot be computed is refused.
- **Storing the value is all it takes.** The write that stores a later moment postpones the job, and one that takes the moment away cancels it. Any other change of the value leaves the job as it was. The same moment after a cancel is a new job.
- **Once.** Its changes commit together with the end of their work. They see the value as it is when it runs, and a time that is never earlier than the deadline.
- **A moment that has passed** runs at the next look of the realm, which is once a second. An event cannot set its own deadline to a moment that has passed, and events cannot lead back to one of them that way either, however many there are. The changes that close the round are refused. Events that wait for a later moment each time may go on for ever.
- **A refusal** leaves the value and keeps the reason. Nothing tries it again until the value says another moment, which also clears the reason.
- **The book** decides for the player when it runs. A closed book refuses instead of skipping, because the moment does not come back.
- **Links** start as they do for a [variable event](#reacting-to-a-variable), and get the keys and `value`.

**Publishing** an event, another deadline for it, or something else in the content that deadline reads, also through a definition or a reference, looks at every stored value of its variable once. A job whose moment stays the same is kept, and one that already ran does not run again. The review says how many values that is, because those whose moment has passed run at once. An event cannot be deleted or given another variable while it still has jobs to run. Finish or cancel them first.

A creator is told while writing when a deadline reads more than `value`, also through a definition.

### Running on a schedule

A `CalendarEventEntry` runs its changes on the realm at each moment of its schedule, also when no engine watches:

```text
schedule   Cron("0 9 * * SUN", Europe/Amsterdam)
changes    offer = [sword, bow, shield].randomOrNull() ?: sword
triggers   New offer
```

- **Once for everyone.** It never runs for each player. Its changes read `scheduled`, the moment they run for, and have no `protagonist`, so using what is kept for a player is a finding while writing. A job for each player is a [deadline](#waiting-for-a-moment-in-a-variable).
- **The next moment is stored**, so it does not move when the realm restarts. A new event, or one with another schedule, starts at the first moment after its publication. Publishing anything else keeps its next moment.
- **Late runs once.** When moments passed while the realm was down, it runs for the last of them, and the schedule goes on from there. When a moment comes while the event is still running, it waits. The last one that passed by then runs next.
- **Once, with one choice.** Its changes commit together with the end of their work. Trying again gives the same random choice, and the next moment another.
- **A refusal** keeps its reason, and the next moment comes as usual.
- **The book** has no player to decide for. **Links** start once, on the server below, and give no `protagonist` (built, not merged; in V1 they start for every player a server holds). A message to everyone goes through Continue For Each Member.
- **Deleting** the event ends its schedule with one publish. No new moment starts, one that is running finishes first, and then everything in that publication goes in together. A server that is on starts the links of the last moment too when it handles that start before it applies the publication. After that the event is gone there, and nothing starts. A moment that is not done after 5 seconds goes with its event and changes nothing. A realm that is stopped lets the delete finish first. After a crash the publication is interrupted like any other, and the event and its moment go on after the restart.

A schedule is a `Recurrence`, which an extension implements by saying the next moment and the last one that passed. One that fails stands still until the next publication or restart, and holds up nothing else. Basic has two:

- **`FixedInterval`** comes back after the same time, from 1 second up. The first time is one interval after it was published.
- **`Cron`** has the five fields minute, hour, day of the month, month and day of the week, and a zone that is always chosen. Lists, ranges, steps and English names such as `MON` work, and `SAT-SUN` is the weekend. When both day fields are limited, either is enough, unless one starts with `*`. A local time that the clocks skip is skipped, and one that comes twice runs the first time only. An expression that cannot be read or never comes cannot be published.

### Which server

A calendar moment, a change of a variable without a player, and a deadline in one belong to no server. So the Calendar Event, the Variable Event and the Deadline Event have two fields for their links. When the variable is kept for a player, the links run where that player is and the two fields do nothing:

| Field | Means |
| --- | --- |
| **Server** | The server that runs the links. Empty means any one that is on |
| **When it is off** | **Skip** the links (the default), or **run them once when it starts**. After several missed moments they still run once |

Its changes always run on the realm, whatever is on. The realm stores each start together with the change, one server takes it, and then the links start there. The fields are built and not merged, see [build-graph.md](build-graph.md). In V1 the links start for everyone each engine holds.

## Requirements

A variable lists requirements on its final value. Each is a condition with an optional message:

| Condition | Message |
| --- | --- |
| `value >= 0` | `Insufficient funds` |
| `value.balance >= -value.creditLimit` | `"Your limit is ${value.creditLimit}"` |
| `value >= previous` | |

They run once after a transaction's body, when their own variable was written, for every writer, Kotlin included. The first that does not hold refuses the write with its message, and nothing of the write is kept. An empty variable counts as its default on either side.

A condition reads `value`, `previous`, the keys, content that never changes by itself, and other stored variables, all as they are after the whole write:

| On | Condition | Message |
| --- | --- | --- |
| `party` | `(value?.members?.size ?: 0) <= 8` | This party is full |
| `party` | `value == previous or previous?.leader != protagonist` | Pass on the lead first |
| `Guild` | `not value.follow { it.overlord }.contains(value)` | No guild can end up above itself |

- When two players take the last place at once, one gets it and the other write is refused as a whole.
- With fields there is one list for all of them: `value` is the thing, `previous` its fields as they were, and it runs when any field is written.
- It never reads a live value, the clock or chance, since the answer would change while nobody writes. That is a `requirement_reads_more` finding, also when a definition does it. So is a field that can be computed, on a resource known only through a reference, because which formula it runs is not known while writing.
- Only a write to its own variable checks it. When another variable can break it too, that is a `requirement_unguarded` warning, until a requirement there reads this variable in turn. The warning names the other variable. A button that adds the requirement there is not built.
- A default its own requirements refuse is a `default_refused` finding. Requirements that read keys or other variables have no value to test at publish.

Reading the keys and other variables is built and not merged. The rules for clearing are in [node-7.md](node-7.md#one-variable-one-final-check), and those for resets in [resetting a player](#resetting-a-player).

There are no variable reactions (decided 2026-12-22). A value that follows from others is a definition. A change that belongs to a write goes in the same `Changes`. A later consequence is an event entry, and a value that ends at a time stores that time.

### Legacy timed data

Legacy timed, cron, countdown, and per session data needs no special storage. A timed value or countdown stores its end and compares it with `now`. A cron reset compares calendar dates, or uses a Calendar Event for shared content. Per session values use a `Session` key, so they are removed when the session ends.

## Due

**Built in node 7g.** The Kotlin side of [durable occurrences](node-7.md#durable-occurrences), whose admission, cancellation and refusal rules apply here. [`DeadlinesTest`](../../services/runtime/realm/src/test/kotlin/com/typewritermc/realm/storage/DeadlinesTest.kt) proves them with an injected clock, and [`StoredRepositoryTest`](../../services/runtime/realm/src/test/kotlin/com/typewritermc/realm/storage/StoredRepositoryTest.kt) that they survive closing and reopening the database.

`Due` is durable time: a stored value with a time (decided 2026-11-04). It is an ordinary `@Key` stored type plus a core source:

```kotlin
interface Due : Stored {
    val at: Instant
}

data class Elapsed<D : Due>(
    override val subscription: StoredSubscription,
    val due: D,
) : SubscribedEvent<StoredSubscription>
```

A `Due` fires once. Without an `Elapsed` rule, the realm removes its row at that time, which is how a highlight ends itself. Recurrence belongs to a published [Calendar Event](#running-on-a-schedule).

KSP reads only signatures, so it finds a timer by its class and generates its `stored()` call and accessor like any stored type. Keys follow the normal [key rule](#keys), and writing again at the same keys replaces the timer. Fields other than keys are ordinary data, also carried to the handler:

```kotlin
data class RewardDue(
    @Key val protagonist: Protagonist,
    val amount: Int,
    override val at: Instant,
) : Due

@Transaction
context(tx: WriteContext)
fun promiseReward(protagonist: Protagonist, amount: Int) {
    rewardDue(protagonist).set(RewardDue(protagonist, amount, at = tx.now + 1.hours))
}

@Rule // realm, exactly once
suspend fun Elapsed<RewardDue>.pay(): Write = AddCoins(due.protagonist, due.amount)
```

The realm is the clock. It keeps an index on `at` and looks once a second for the ones that passed, the earliest first. Admission enqueues work for that one deadline. The handler's writes, its work token and the removal of that `Due` row settle in one transaction.

- **Replacing or clearing** the row deletes its deadline and its work in the same transaction, so a handler that is already running can no longer settle.
- **Changing other fields** and keeping `at` keeps the deadline. The handler sees the row as it is when it runs.
- **Storing it again** from its own handler is allowed for a later time. A time that has passed is refused, so a handler cannot repeat itself without end.
- **A refused handler** leaves the row and keeps the reason. Nothing tries it again until the row gets another `at`, or is cleared and stored again.
- **A missing input refuses.** When a required parameter of the handler has no value, such as the wallet a job pays into, the row stays and the reason names that parameter. The input arriving later does not bring the end back. Returning null is the way to end the row without a write.

KSP rejects an `Elapsed` handler that does not return a transaction, and a maintained rule that returns a `Due`, because the realm would put it back when it ends.

The realm reads `now` from a clock it is given, and a test can advance that clock (decided 2026-11-06 for [game verification](game-verification/README.md#obligations-on-typewriter)). The engine's clock is given to it the same way ([interactions.md](interactions.md#steps)). A test that waits on a timer advances the realm clock past `at` instead of waiting, and a future `Due` never counts as in flight work for its subject ([Who waits for a commit](#who-waits-for-a-commit)).

Handlers on `Elapsed<D>` are stored only (decided 2026-11-04). The realm reaches engines only through stored commits, no events are queued for offline protagonists, and an event without an origin is best effort ([live-data.md](live-data.md#routing)), so a live effect at a time goes through owed state:

```kotlin
data class ReminderDue(@Key val protagonist: Protagonist, override val at: Instant) : Due
data class Reminder(@Key val protagonist: Protagonist) : Stored

@Rule // realm, exactly once
suspend fun Elapsed<ReminderDue>.owe(): Write = OweReminder(due.protagonist)

@Rule // engine: at once if online, otherwise at join
fun Added<Reminder>.send(reminder: Reminder, chat: HasChat) {
    when (ClaimReminder(reminder.protagonist).ensure()) {
        Committed -> chat.send("Your buff is ready")
        is Refused -> Unit
    }
}

@Transaction
context(tx: GuardedTransaction)
fun claimReminder(protagonist: Protagonist) {
    tx.require(reminder(protagonist).get() != null)
    reminder(protagonist).clear()
}
```

Every engine holding the protagonist sees `Added`, and the claim picks one winner. A crash between the claim and the effect loses the effect and never doubles it.

Guarantees:

- **Exactly once effect.** The handler's writes and its work token settle together, so a crash reruns only what is not done.
- **One settlement rule** per `Due` type. Further consequences are ordinary stored events.
- **Catch up.** Dues that passed while nothing ran fire once on startup.
- **Lifetime.** A `Due` follows the normal [owners](#owners-and-lifetime) rule: it is removed when any key identity ends.
- **Precision** is seconds and up. Below a second, use `Tick`.

## Derive with a `Stored` result

A maintained `@Rule` with a `Stored` result returns a value or `null` to retire it. The receiver determines how to find candidates. A stored receiver starts with existing rows. A published entry with a free protagonist starts with every known protagonist, including offline players with no rows. A condition such as `coins == 0` must include them.

First admission records the identity. Disconnect leaves it eligible. A reset clears underlying data, except what a requirement [keeps](#resetting-a-player), and schedules fresh answers, including defaults. Forget removes eligibility, owned rows and pending work. Both fence outstanding writes and evaluations by ending the old owner lifetime. Replaying a decided submission still returns its historical decision.

Publication and rule changes start resumable scans in stable key order. New admissions and writes participate immediately, including keys behind the scan cursor. Each turn reserves background progress while giving demanded work priority. An incomplete scan cannot claim that all results are current.

```kotlin
@Rule
fun QuestStage.owed(): SwordOwed? = ...
```

Rules:

- The result is saved, so it survives server moves, rejoins, and multiple servers.
- A stored result has one concrete addressable type. Its key roles resolve from the invocation binding before the body runs. Name an ambiguous role explicitly through the binding plan. Returned keys must match that reserved address. Returning null keeps ownership of the address; removing the rule or its receiver retires ownership. Output identities cannot be invented inside the body.
- One maintained declaration owns each stored result declaration. Its key plan retains every receiver and enumerated identity role, so distinct invocations cannot collapse onto one output. An aggregate needs its own receiver domain rather than competing per-entry producers. These checks run during linking. Unexpected conflicting bindings produce diagnostics without blocking other maintenance; a retiring owner delays admission while the scan yields its turn.
- Replace the recorded dependencies even when the answer stays equal. Only a value change emits `Added`, `Changed` or `Removed`. Observe absence, query membership and closed gates so a later change can make the rule applicable.
- Stored derives are pure over their tracked inputs and rerun only when an input changes.
- A cycle between derives is a realm check error.
- A stored derive that reads a mirror keeps its last result when that input vanished by `Tracking` (a quit or server move). A warning in the realm that such a derive cannot run offline is designed and not built.

The same `@Rule` shape with a `Live` result is a computed mirror (see [live-data.md](live-data.md)).

## Offline changes

Stored data can change while its protagonist is offline, for example through a panel edit or a `Due`.

- A stored event rule returning a portable `Write?` or `GuardedWrite?` runs on the realm. The realm evaluates that call as part of completing the pending work. Returning null finishes the work without a write. Calling `ensure()` inside this rule would wait on the work currently being completed.
- A live event rule returning `Unit` runs on eligible engines. Acquiring or losing an observation produces `Because.Tracking`. A change to confirmed data produces `Because.Value`. Predictions never emit stored events.
- Each committed journal occurrence keeps its original values for the realm handler. If a value changes from 9 to 10 and back to 9, both occurrences remain distinct. The returned write and completion of that work commit together. A delayed occurrence cannot write into a recipient lifetime created after it occurred. A maintained rule instead recomputes the current answer from its tracked inputs. Passing time is not one of them, so a rule whose fields read `now` answers for the moment an input last changed. A live observer recovering from a gap can miss both transitions.
- To pay every member, also those who are offline, write it as one change: `club.members.forEach { it.coins += 25 }`. A [`ContinueForEachMember`](events-and-handlers.md#protagonist-is-an-ordinary-value) reaches only who is on the network (decided 2026-12-27). All of this is built and not merged.
- Firing links needs an engine (decided 2026-11-04). For a player that is the engine that holds the player, so the links do not start while the player is offline. An event without a player starts its links once, on [one server](#which-server), and can wait until that server is on. Firing from the realm is an error, not a silent no-op. This matches legacy, which watches facts only for online players.
- Live reactions to a moment can be missed, and missed events are never replayed. The guideline is **store what is owed, not what happened**: a derive produces owed state, and a live handler acts on it whenever the protagonist is online.

The handler asks for a live trait, so it runs only while the protagonist is online. It fires per live connection while the value exists: when `SwordOwed` appears (`because = Value`), and again at each join or server move (`because = Tracking`). So it must be safe to repeat. A stored only handler fires once, on the realm.

A derive owns its result, so a handler cannot remove `SwordOwed`: the next input change would derive it again. The derive reads what was already given, and a guarded transaction picks one winner:

```kotlin
@Rule
fun Coins.owed(given: SwordGiven?): SwordOwed? =
    if (value >= 10 && given == null) SwordOwed(protagonist) else null

@Transaction
context(tx: GuardedTransaction)
fun claimSword(protagonist: Protagonist) {
    tx.require(swordGiven(protagonist).get() == null)
    swordGiven(protagonist).set(SwordGiven(protagonist))
}

@Rule
fun Added<SwordOwed>.give(owed: SwordOwed, inventory: HasInventory) {
    when (ClaimSword(owed.protagonist).ensure()) {
        Committed -> inventory.give(sword)
        is Refused -> Unit
    }
}
```

The realm and the inventory cannot commit together, so a crash between the two steps costs something. This is the pattern to teach and the one the layer 6 demo uses: claim first, so a crash can lose a reward but never duplicate one. It is not a framework rule; an extension may choose the other order.

Designed, not built: a realm check warns about live handlers on `Changed<T>` when T can change offline.

## Checks

The stored data checks from the one check list:

| Where | Severity | Check |
| --- | --- | --- |
| KSP | build error | A key field whose type cannot be a [key](#keys). |
| KSP | build error | A live parameter on an `Elapsed<D>` handler. |
| Realm | error | Keys of a stored reader that cannot be filled from scope. |
| Realm | error | A cycle between derives. |
| Realm | warning, not built | A live handler on `Changed<T>` when T can change offline. |
| Realm | warning, not built | A stored derive reading mirrors (not offline capable). |

Errors block publication; warnings never do.

## Open

- Stored reads as query graph inputs (type plus partial key), so a stored commit reruns the realm checks and searches that read it (layer 10, [closed-beta-roadmap.md](closed-beta-roadmap.md)).

# Overrides

A variable can read as something else for a while. An **Override** says: while this is true, read this variable as that. When it stops, the saved value is back, and nothing has to put it back.

Accepted 2026-12-28 as the design of node 15, and built on 2026-12-29. It replaces Holds, with their grace, adoption and snapshots. It builds on [variables](stored-data.md#variables) with keys and fields. What was built, and where that differs from the design, is under [Build order](#build-order). What was tried before is under [Tried](#tried).

## The entry

An Override is an entry on a manifest page, next to the audiences. It always has these five fields:

| Field | Holds |
| --- | --- |
| **Variable** | The variable it changes, or one field of it, such as `Faction.war_points` |
| **For** | One line for each key of that variable, see [For](#for) |
| **During** | A yes or no formula. The override is in force while it is true |
| **Value** | What the variable reads as. Its type follows the variable. In it, `value` is the value below this override |
| **Keep Longer** | How long it stays in force after During is no longer true, nothing by default. See [Keep Longer](#keep-longer) |

```text
Opened by the plate, by itself
  Variable     gate
  For          no keys
  During       plate.members.size > 0
  Value        "open"
  Keep Longer  3 seconds

Weak in the swamp, under the audience Swamp
  Variable     damage
  For          protagonist = protagonist
  During       true
  Value        value * 0.5
  Keep Longer  0 seconds
```

```kotlin
data class OverrideEntry<T>(
    /* page, name, placement */
    val variable: Ref<VariableOverrides.Override, Overridable>,  // a variable, or a thing of the game
    val field: String,                // the id of the one field it changes, empty for a variable of one value
    val keys: List<FilledInput>,      // shown as For, one line per key that is filled in
    val during: Var<Boolean, InteractionContext>,
    val result: Var<T, OverrideContext<T>>,  // shown as Value
    val keepLonger: Duration,
) : AudienceChild, VariableOverride<T>, DecidesLive
```

- **No links.** An override starts nothing by itself. A [Variable Event](#events) does.
- **No priority field.** The priority comes from a [configuration](#priority).
- **It cannot stay on by accident.** It is in force because a formula is true, not because something started it. So it ends with a crash, with a player who leaves and with the entry.
- **Any number** of overrides can change one variable, from its own book and from every book that [imports](#other-books) that book.
- **Saving goes on.** A save during an override lands underneath it and shows when the override ends.

### By itself or under an audience

An Override can stand by itself, or hang under an audience. Under an audience it is in force for who is inside, while During is true as well.

- Under an audience, only a variable with a player among its keys can be chosen. `gate` has none, so it is not in the list, and a link from the audience to such an override is refused.
- Nothing hangs under an override.
- The audience is one of the same book, since hanging under it is a link that the audience owns, so the book of the audience would have to import the book of the override. Naming an entry of an imported book, as Variable and For do, is fine. For an audience of an imported book, the Override stands by itself and asks in During: `spawn.contains(protagonist)`.

### For

`For` looks like the values on a [link](events-and-handlers.md#inputs-and-values): the name of the key, and what goes in it, as a value or a formula.

| Variable | For | Changes |
| --- | --- | --- |
| `gate`, no keys | | The one gate |
| `shop_open(npc)` | `npc = smith` | Only the shop of the smith |
| `shop_open(npc)` | `npc` is every one | Every shop |
| `damage(protagonist)` | `protagonist` is every one | Each player for whom During is true |
| `Faction(name).war_points` | `name = "Red"` | One field of one faction |
| `mood(npc, protagonist)`, under Swamp | `npc = smith`, `protagonist = protagonist` | How the smith feels about who is in the swamp |
| `debt(from, to)`, under Swamp | `from = protagonist`, `to` is every one | What people in the swamp owe |

- **A key that is left alone means every one**, and the editor says so on the line. On a link an empty input is an error; here it is the usual case.
- **Under an audience, a player key that is left alone is the player inside.** A line can also say so with `protagonist`, which only an override under an audience has. With two or more player keys, one line has to read `protagonist`. The editor asks which one is inside until it does.
- **During and Value read the keys by name**, so `npc` is the NPC it is about.
- **The name of an `Id` key is the thing itself** (decided 2026-12-31). Such a key is filled in by Typewriter and says nothing on its own, so for a `Party(party: Id)` the name `party` is the party, with its fields:

  ```
  Override "Feared party"
    Variable     Party, field title
    For          party = every one
    During       party.kills >= 10
    Value        "Feared " + value
    Keep Longer  nothing
  ```

  The creator chose that name for the key, so it reads as what it is about. A fixed word such as `this` would be a second name for the same thing. A field that the override changes itself cannot be read, as with [any other](#reading). `value` stays the value below it, here the title.
- **Which use it is, is a key too.** A variable that a [reusable book](book-composition.md#a-reusable-book) shows has one value per use. An override on `Gate.open` outside that book has `gate` as its first line: `gate = north_gate` for one, or left alone for every gate this book can name. An override inside the book has no such line, since it is always about its own use.
- **With fields**, an override changes one field, just as a change writes one field at a time.

### The book

The `protagonist` decides whether the book applies, as for [any entry](events-and-handlers.md#firing-and-triggered). When it does not, the override does nothing for them. Without a `protagonist` nobody is asked.

### Other books

**Nothing from another book can be used unless this book imports it** (decided 2026-12-28, for every use and not only for names in formulas). For an Override that is:

| Use | From |
| --- | --- |
| **Variable** | This book or an imported one. The list shows no others |
| An entry named in **For**, such as `npc = smith` | The same |
| Names in **During** and **Value**, also an audience or a Definition | The same |
| The audience it [hangs under](#by-itself-or-under-an-audience) | This book |
| **Override** on a Variable Event | This book or an imported one |

- **The book of the override imports the book of the variable**, never the other way round. The economy does not know which stories change its prices.
- **A key left alone names nothing**, so it needs no import. `shop_open(npc)` for every one also covers a smith of a book that this one does not import.
- **A thing of the game is in no book**, so the weather needs no import, and two books that do not know each other can both change it.
- **Following any override needs no import.** An event in the book of the variable with Override left empty also hears overrides of the books that import it. An event about one certain override is best kept in the book of that override, which already imports the variable.
- **Some things look the other way**, from the variable to the books that import its book: working out what it reads as, an event that follows any override, the layers in the inspector, the note in `Changes`, and the warning about the same priority. They tell about an override of another book and do not make it usable.
- **The check against circles does too.** Two books that both import `gate` and `lever` can make a circle together without knowing each other. The error stands on the override that closes it and names the other book.

What [imports](book-composition.md#imports) give is built for names and links, so nothing here has to wait for it.

### Keep Longer

An override can stay in force for a while after its During is no longer true, such as a gate that closes three seconds after the last one steps off the plate.

- **Nothing happens in between.** The value never flashes back, and [An override ends](#events) comes after the wait.
- **Coming back starts over.** When During is true again meanwhile, the full time counts from the next time it stops.
- **It is only about During.** Who leaves the server or the audience, or a line in For that means someone else, ends it at once.
- **A key that is left alone and is no player** cannot wait, since a server cannot list everything it could be. The override then ends together with its During.

### When a formula has no answer

- **During** that fails or has no answer: the override is not in force. One that waits for something that is loading makes whoever reads the variable wait too.
- **Value** that fails: whoever reads the variable fails too and names the override. Showing the saved value instead would hide the mistake.

## Combining

One rule: **start from the saved value, or the default when nothing is saved, and let each override in force change it, from the lowest priority to the highest.** Each sees the value below it as `value`. [Changes to an event](events-and-handlers.md#verdicts) merge the same way.

| Wanted | Value |
| --- | --- |
| The most important one wins | `"open"` |
| All of them count | `value * 2`, `value + 3` |
| The strongest counts | `max(value, 3)` |
| It stays while anyone wants it | `false` in each of them |

So there is no setting for how a variable combines.

### Priority

The priority is one number for events and overrides together. It is set with a [configuration](configurations.md) for the realm, a book, a page or an entry, where the closest one counts, and moves there from `Page.priority`. When two overrides on one variable have the same priority, the editor warns, and the order is the same every time. It does not warn when their lines name two different fixed keys, such as `smith` and `baker`, since they never meet. The setting shows on overrides and on events that can be stopped, because nothing else reads it.

## Reading

Every formula can ask for three values:

| | Gives |
| --- | --- |
| `gate.saved` | What is saved, or the default |
| `gate.current` | What it reads as now, with the overrides |
| `gate.overridden` | What the overrides make of it, or null when none is in force |

`overridden` also shows an override whose value equals the saved one, which comparing the other two would miss.

Just the name gives the one that fits the field:

| Where | `gate` is |
| --- | --- |
| Formulas, conditions, audiences, texts, the values on a link, a Formula Event | current |
| `value` in a Deadline Event | current |
| `Changes`, of every entry, also in a Definition they use | saved |
| Requirements | saved, and only that. They guard what is saved |
| `gate.all` | saved. It lists stored rows |

```
coins += 5                             // 10 becomes 15, also when an override shows 1000
coins += 10 * coin_factor.current      // counts the double weekend
coins += 10 * coin_factor              // does not: this is the saved factor
```

- **The editor adds a note** in `Changes` on a name that an override changes, and one press makes it `.current`. The second and third line above show why it matters. What a change writes to gets no note.
- **Kotlin that reads a variable** with `variableValue(...)` gets the saved value, since it is what Kotlin writes to.
- **It goes at the end:** `victim.damage.saved`, `club.bank.current`.
- **`During` cannot read what it changes.** `gate`, `gate.current` and `gate.overridden` lead round in a circle, also through a definition or another variable, so the editor refuses them. `gate.saved` is fine. An audience is checked for this today (`LiveSelfReads`).
- **The three names are taken.** Right behind a variable they always mean this, before a Definition or a field of that name. A variable cannot have a field with one of these names. When its type has one, that is `stamina.current.current`.
- **A null override of a nullable value** reads as null through `overridden`, like no override. The [event](#events) does see it, since it looks at the override and not at the value.
- **While something is loading**, the variable waits. It does not show the saved value first.
- **A change that asks for `.current`** takes it along from the server that ran the entry, so the realm decides with what the player saw. The server tries the change to see what it asks for, and the realm rolls the same. When something was saved meanwhile and the change then asks for another value, it is refused. So its chain waits for the realm, as with any change that can be refused.
- **A rule on a variable reads what is saved only.** The realm checks it at every save and does not know what an override makes of a value, so `.current`, `.overridden` and things of the game are errors there. A condition on an event that the realm runs cannot read things of the game either.

## Events

The **Variable Event** gets one more field, **Runs When**:

| Runs When | It runs when | `previous` and `value` |
| --- | --- | --- |
| **It reads differently** (the default) | What it reads as changed, by a save or an override | What it read as, before and after |
| **A save changes it** | The saved value changed, also when an override hides it | The saved value, before and after |
| **An override begins** | An override comes into force | What it read as, before and after. They can be equal |
| **An override ends** | An override is no longer in force | The same |

With the last two there is a field **Override**. Empty means any: it begins with the first one in force and ends with the last, which is when `overridden` changes between null and a value. With one chosen, only that one counts, also while a higher priority hides it.

A save that reads the same as before, such as clearing a value that equals its default, runs only with A save changes it. Making or ending a thing always counts as reading differently.

Only overrides of the variable of the event can be chosen. An event that runs when an override begins or ends waits for an override, so the check against circles of saves does not follow it. A save can still get there: when During reads the variable that the event writes, the two can keep starting each other. The editor does not warn about that, see [Later](#later).

The rest is the [Variable Event](stored-data.md#reacting-to-a-variable) as it is: it gives the keys, `value` and `previous`, its links run for the player, and without a player once on [one server](stored-data.md#which-server).

With Override left empty, for a gate that a plate and a lever both open:

| What happens | Saved | Reads as | What runs |
| --- | --- | --- | --- |
| Somebody steps on the plate | closed | closed, then open | It reads differently, An override begins |
| The story saves `broken` | closed, then broken | open | A save changes it |
| The lever is pulled too | broken | open | Nothing |
| They step off the plate | broken | open | Nothing |
| The lever goes back | broken | open, then broken | It reads differently, An override ends |

A **Deadline Event** reads the moment from what the variable reads as. An override can move that moment. When it ends, the saved moment counts again. A moment that ran does not run again when an override moved it away and back.

### Without a server

Overrides are worked out on servers. The realm runs these events, also when no server is on.

- **A server tells the realm** what a variable reads as and which overrides are in force, for the variables that an event follows or that a realm formula reads as current. The realm keeps that next to the saved row and compares it with what it was told before. Without such a note it reads the saved value.
- **What a server told counts while that server is on.** It says so every 20 seconds. After a minute of silence, or when it stops, what it told no longer counts. It stays known, so a server that comes back tells only what is different. When several servers say the same, it counts until the last of them stops.
- **The realm has to know the server and the player first.** Until then the server waits, and after a wipe it tells everything again.
- **Stopping starts nothing**, and neither does a player who leaves. Everything reads the saved value then. Once a server or the player is back, the difference with what was told before starts the event.
- **No save is missed** with "A save changes it", as today. An override that lasts only a moment can be missed, and so can a value in between while an override is in force.
- **An override on every NPC starts no Variable Event**, since it would run once for each NPC there is. The editor says to choose one in `For`. This holds for every key except a player, where every one means who is online.
- **An override that changes all the time**, such as one over a distance, would tell the realm all the time. The editor should warn, which is not built. How much is fine is not measured.

### Servers with different books

Decided 2026-12-30, not built. It comes when servers can [select their books](book-composition.md#imports). Until then every server runs every book, so they all work out the same, except for a formula that reads something of one server.

A server runs only the overrides of its own books, and never gets a book it did not select. So one server alone cannot know what `gate` reads as when another one runs an override on it. **Servers tell the realm what their overrides make, the realm puts all of them in order of priority, and everyone reads that one answer.** The highest priority wins for everyone, whichever server it runs on.

```text
Opened by the plate, in the book Harbour, which server 1 runs, priority 1
  Variable     gate
  For          no keys
  During       plate.members.size > 0
  Value        "open"
  Keep Longer  0 seconds

Set on fire, in the book Siege, which server 2 runs, priority 5
  Variable     gate
  For          no keys
  During       siege
  Value        value + ", burning"
  Keep Longer  0 seconds
```

| What happens | Server 1 tells | Server 2 tells | Everyone reads |
| --- | --- | --- | --- |
| Nothing | | | `closed`, what is saved |
| The siege begins | | `closed, burning`, made from `closed` | `closed, burning` |
| Somebody steps on the plate | `open` | The same as before | Still `closed, burning`. Server 2 made that from `closed` |
| The realm tells server 2 that `open` is below its layer now | | `open, burning`, made from `open` | `open, burning` |
| Server 2 stops | | Nothing that counts | `open` |

**How they are combined**

- **A server tells one layer for each override in force**, not one final value: which override, for which row and field, what it made, and what it was made from when its Value reads `value`. The realm cannot read everything a Value reads, such as a health.
- **The realm orders the layers** by the priority in the published content, and by the same fixed order as today when two are equal. It reads the priority itself and does not take it from the servers, so two servers that are a publication apart cannot disagree about it.
- **A Value that uses `value` sees the layer below it, also from another server.** The realm tells each server what is below its layers, and that server works its layer out again.
- **The highest layer always counts, as it was made last.** When what is below it changed, everyone reads its last answer until its server made it again. So an answer can be late, but everyone reads the same one. Once nothing below changes any more, it is right after one trip for each layer above the change. Waiting for an answer made from the newest value would be wrong: with a value below that changes faster than a trip, that answer never comes.
- **A server tells a layer once it knows what is below it.** Before that it has nothing to make it from.
- **An override that several servers run is one layer.** It is in force while one of them says so, such as a During that counts who is on this server. When they make something different of it, the server whose name comes first counts, so it is the same for everyone.
- **A row with one player among its keys is worked out by the server that player is on**, alone and at once, as today. So an override in a book that only server 2 runs does nothing for a player on server 1, also when its For names them (decided 2026-12-31). With an override in the book `Siege` that only server 2 runs, a player whose title is saved as `Farmer` stays `Farmer` on server 1.
- **A server works a row out by itself when that cannot be seen.** That is when all servers that are on run all its overrides, and those read only what is the same on every server, such as saved values, the time and the members of an audience. Then all make the same, without the trip. An override that reads something of one server, such as `here`, always goes through the realm. So both ways always give the same answer.
- **An override that leaves a key alone**, such as one on the price of every shop, has no list of rows to tell. Its servers tell a layer for the rows that somebody reads: who reads one asks the realm, and the realm asks the servers that run an override on it. Until they answer, the variable is loading.
- **A Value that fails** is a layer too. Whoever reads the variable fails and names the override, as on one server.
- **A server that stops takes its layers along** at once. One that is silent does after a minute, as [above](#without-a-server). During that minute its last layers count.
- **The delay** is one trip to the realm and back, and one more for each time the order goes from one server to another with a Value that uses `value`. How long that takes is not measured.

**To weigh when it is built:** a server could tell the answers its Value read, without `value`, and the realm would work out all Values itself, one after the other. That takes one trip however many layers there are. It needs every function a Value can call to run on the realm too, which is not checked.

**What has to change for it.** Nothing that is built today is in the way, and nothing is released, so it can simply be replaced:

- A server tells the realm the final value of a row now, and two servers that tell something different overwrite each other (`ToldOverrides`). That becomes a row for each server with its layers. Only the write that stores it and the few places in the realm that read it know what it looks like.
- A server tells only the variables that an event or a realm formula needs. That grows with every variable whose overrides are spread over servers.
- A server reads what its own overrides make. For such a variable it reads the answer of the realm instead.

## Things of the game

The weather, a sidebar or the game mode are also one thing that several features want, so they use the same layers. The bottom is what the game itself would show, instead of a saved value.

- **One value** (weather, time, walk speed, game mode) stands in the same list as the variables and uses the Override entry. Its keys are mostly the player.
- **More than one value** (sidebar, tab list) keeps an entry of its own, with During and its own fields. It has no For, because the player is its only key and During or an audience already says who.
- **They are in no book.** The realm makes one of each in a section of its own, called **Game**, and every book can read them by their name: `weather`, `time`, `walkSpeed`, `gameMode`, `locked`, `hotbar(slot)`. An extension declares one as a `GameValue`, with a formula that gives what the game itself says. A creator's own name that is nearer wins.
- **They cannot be written.** A formula in `Changes` that tries is an error that points to an override.
- **An extension adds its own.** A Variable Event follows variables only.

| Thing | At the bottom | Several at once | When all are gone |
| --- | --- | --- | --- |
| Sidebar, tab list, experience bar, compass | What the game shows | The most important wins | The game's own is back. The tab list becomes empty, so what another plugin showed there does not come back |
| Weather, time, walk speed | The value of the world or player | The most important wins, or `value * 2` | That value is back |
| Game mode | The mode the player had, saved | The most important wins | That mode, or the one something else set meanwhile |
| Being locked in place | Free | The most important wins | Free at once. They never left their place, so nothing is saved |
| Camera | The player's body and place, saved | The most important wins | Back in their body, in their place |
| A hotbar slot | The player's item, saved | The most important wins | Their item, also after a crash |
| Looks and activity of an NPC | What the NPC entry says | The most important wins | The next activity starts where the NPC stands |
| Hidden players, no scrolling, no action bar | Allowed | It stays while anyone wants it | Allowed again |
| Potion effect | The player's own effects | The strongest, as in the game | Their own effect, with the time it has left |
| Boss bars, particles, looping scenes | None | Side by side, no competition | Only that one goes away |

What a creator can count on, for the ones that are built:

| Name | Holds |
| --- | --- |
| `weather` | `Clear` or `Rain`. The game shows thunder to a whole world only |
| `time` | The time of day in ticks: 0 is the morning, 6000 noon, 18000 midnight. The sky stands still while it is overridden |
| `walkSpeed` | How fast a player walks before sprinting and potions, 0.1 normally |
| `gameMode` | `Survival`, `Creative`, `Adventure` or `Spectator`. What something else gives meanwhile waits until the override ends |
| `locked` | Whether a player is kept where they are. They can look around, and fall when nothing is under them |
| `hotbar(slot)` | The item in a slot, 1 to 9. For has to say which slot. The player cannot move, drop or put away an item an override shows, and it is never taken as payment |

In Kotlin what a player is shown is one [`Live`](live-data.md) value, `Shown`. The engine works out which overrides are in force and what they make of it, for every thing of the game with the same code, so an extension only applies the outcome:

```kotlin
data class PlayerWeather(
    override val name: String = "weather",
    override val keys: List<Parameter> = FOR_A_PLAYER,
    override val holds: OneValue<Weather> = ownOf("ownWeather"),  // what the world itself says
) : GameValue

@Rule
suspend fun Added<Shown<PlayerWeather, Weather>>.show(player: HasOwnWorld) = player.showWeather(value.value)

@Rule
suspend fun Changed<Shown<PlayerWeather, Weather>>.show(player: HasOwnWorld) = player.showWeather(new.value)

@Rule
suspend fun Removed<Shown<PlayerWeather, Weather>>.show(player: HasOwnWorld) = player.showWeather(null)
```

An entry with fields of its own, such as the tab list, implements `ShownEntry` and is shown as `Shown<TabListEntry, ShownFields>`, which has every field of the one that wins. Something a player has several of, such as the slots of the hotbar, is `Shown<PlayerHotbar, ShownByKey>`.

**Without a player.** A thing of the game without a player among its keys is shown once, for the server, as `ShownHere` instead of `Shown`, with the engine as its key. Its handlers run while nobody is here too. Everything else Kotlin can hear without a player is in [live-data.md](live-data.md#whose-values).

### No snapshots

A snapshot remembers how things were and puts that back later. That is wrong as soon as something else changes meanwhile: a potion snapshot gave back 180 seconds where 120 were left. With layers the bottom was never gone. Only what the game really takes away is saved, so a crash loses nothing. An item and a game mode are saved in the player's own data on the server. The game saves that in the same moment as their inventory and their mode, so after a crash an item is never there twice and never gone, and another server knows nothing of it. A place will be ordinary [stored data](stored-data.md). Content that changes where a player lands after a scene writes that stored place, and the player gets one teleport. A potion effect is given for a short time and renewed, so the game keeps the player's own effect running underneath.

### Switching

| Between two overrides | What the player sees |
| --- | --- |
| The next takes over at once | One update. Nothing is removed and added |
| A tiny gap | The first one stays for up to half a second, then the next takes over |
| A longer gap | After half a second the bottom is back, then the next one starts |

The wait is only in what is shown. The value changes at once, so a gate does not stay open in a formula. It is half a second. Something that keeps a player from doing what they want, such as `locked` and later scrolling and blocked buttons, has none, so they are free at once (`EndsAtOnce`).

## What replaces a Hold

Records that are designed again still speak of Holds: [interactions.md](interactions.md), [dialogue.md](dialogue.md) and [scenes.md](scenes.md). Read them with this table:

| Was | Is now |
| --- | --- |
| A Hold type, or a lane | A thing of the game with its keys |
| A derive that returns a Hold | An override in force |
| The holder key | An ordinary key |
| Hold priority | The [priority](#priority) of the entry |
| Grace and adoption | [Switching](#switching), in what is shown |
| `TakeSnapshot`, `RestoreSnapshot`, `Snapshot<H>` | Nothing, or stored data for what the game takes away |
| Input holds | Things of the game that are allowed at the bottom |
| A keyed hold, one per NPC or command | An extra key, side by side |

Not answered here, and left to the new design of interactions (16):

- **When two interactions clash.** Layers say what is shown, not whether a second dialogue may start.
- **What a step shows while its chain goes on.** The grace of a Hold waited until the chain had settled. The half second does not cover a chain that waits for the realm, or a camera that stays until a teleport is done.
- **A snapshot that was read as a value**, such as where the player stood for a leash.

## Build order

Each part works by itself and can be shown to a creator. All eight are built, in one PR.

1. **An override on a variable**, by itself or under an audience. The entry with its first four fields, the one place in the engine that reads a variable, the list that shows only fitting variables of this book and the ones it [imports](#other-books), and the check against circles.
2. **Three values:** `saved`, `current` and `overridden`, the note in `Changes`, and taking the current value along with a change.
3. **The priority as a configuration**, for events too.
4. **Events:** Runs When on the Variable Event, and a Deadline Event that sees overrides. Servers tell the realm what an overridden variable reads as.
5. **Why is it so:** the inspector of a variable lists its layers, the winner first and what is saved at the bottom, with the During and the book of each one.
6. **The first things of the game:** weather, time and walk speed in the list, the tab list with its own entry, and the wait in what is shown. The sidebar and the action bar need the wire and are 15w. Kotlin hears a change [without a player](live-data.md#whose-values) too.
7. **Things that are given back:** game mode, a hotbar slot, being locked in place.
8. **Keep Longer:** a fifth field on the Override, a duration for which it stays in force after During became false. An override ends after it.

The other [things of the game](#things-of-the-game) are in no part. Each comes with the first feature that needs it: the potion effect and the title with scenes (18a), blocked input with interactions (16) or the tools in the game (25), and the boss bar with the conversion track. The same goes for [`Runtime`](interactions.md#runtime-objects).

## Tried

Overrides ran in the real engine on ordinary variables, on the code of node 11 before its variables half, and were taken out again:

| Tried | Outcome |
| --- | --- |
| A gate for everyone, without a player | Works, also with a save underneath |
| A value per player, and stacking with `value` | Works |
| A Formula Event that follows an overridden variable | Starts once |
| Saving during an override | Stays clean for a variable with a saved row. Without one it was not tried, see below |
| An override under an audience, with a During | Works with the membership audiences have, and tells its start and end once |
| A sidebar that changes owner | One update |
| An override that reads its own variable | The engine finds the circle and does not hang, but that variable breaks. So the editor must refuse it |
| Telling Kotlin about a change without a player | Did not work until the engine also watched values owned by an entry, a small change |
| A potion effect the player already had | Works with short renewed effects in Minecraft's effect code, without a server |

It took one place: `SourceEvaluationEnvironment.exported` reads a variable for every formula. `Changes` read the row in their own transaction (`ChangeEnvironment.exported`), but still come back to that one place in two cases: a variable without a saved row, for its default, and a Definition that itself reads a variable. Both have to skip the overrides, or `coins += 5` could save the 1000 that an override shows. The first tests of part 1 are these two cases.

## Not proven

- `For` with an NPC, since there are no NPCs yet.
- More than one server. Servers with the same books work out the overrides from the same information, so they agree. A During that reads something that differs per server breaks that, and the editor has to warn. [Servers with different books](#servers-with-different-books) are designed and not built.
- Giving back an item or a game mode after a crash of a real server.
- How fast many overrides are, and overrides that change all the time. The editor does not warn about those yet.
- **Imports (13).** Overrides need these from them:
  - Variables with their fields, Definitions, audiences, overrides and entries that can be a key, such as an NPC, can be used by a book that imports theirs.
  - A quick answer to the question which books import this one, in the editor and on a server. Then only the overrides of those books are looked at, not every entry of every book.

## Later

- **A warning for an event and an override that keep starting each other** (decided 2026-12-30: not now). An event that runs when an override begins can save a variable that the During of that override reads, so it ends, and an event on that end can save it back. The creator sees something flicker in the game. The warning needs a list of which formulas read a variable, which does not exist.

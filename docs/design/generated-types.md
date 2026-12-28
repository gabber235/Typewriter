# Generated types

> See the [node 10 design](node-10.md) for the current proposal. Keep the measurements as historical evidence. Recheck current schemas and reject lossy mappings.

Minecraft has more than 100 item components and more than 150 entity types. Typewriter owns its data, so each needs a typed record and a mapping in the engine. The Gradle task `generateItemSources` writes them from `schema/items.shapes`, which people review and the build checks against the game schema. Types written by hand take priority. Decided 2026-11-05 in the layer 10 rough design.

The output is ordinary typed Kotlin. The schema is only an input: nothing serialized or raw reaches our data.

**Built (#684), in another form than sketched below:** item component records and their Paper adapters, in `services/runtime/engine/capabilities/minecraft-schema`. **Not built:** entity data.

## What it writes

The first generator runs once and holds no Paper. Counts are from the schema on 26.2.

| What | How many | Example |
| --- | --- | --- |
| Component types | 111 | `Food`, `Glider`, `MaxStackSize` |
| Named records | 59, many of them components | `ToolRule` |
| Enums | 28 | `Rarity`, `DyeColor` |
| Id types, each a [domain](domains.md) | About 40 | `JukeboxSong`, `Attribute` |
| Sealed families | A few | `ConsumeEffect`, with 5 kinds |
| Entity data | 136 groups and types | `Sheep`, `Breedable` |
| Shape list | 1 file | Compared with the shape lock |

The shape of a component decides its class:

```kotlin
// A number. The schema also gives the range, 1..99.
@TypewriterType(id = "...") @JvmInline
value class MaxStackSize(val value: Int) : ItemComponent

// No fields.
@TypewriterType(id = "...")
data object Glider : ItemComponent

// An enum used by one component: the enum is the component, so there is no second type.
@TypewriterType(id = "...")
enum class Rarity : ItemComponent { COMMON, UNCOMMON, RARE, EPIC }

// A shape that depends on a type field.
@TypewriterType(id = "...") sealed interface ConsumeEffect
@TypewriterType(id = "...") data class PlaySound(val sound: Sound) : ConsumeEffect

// An id type, and its name in formulas: minecraft.jukeboxSong.cat
@TypewriterType(id = "...") @JvmInline
value class JukeboxSong(override val key: String) : DomainValue
val Minecraft.jukeboxSong: Domain<JukeboxSong> get() = Domain()
```

Value types inside components split the same way (decided 2026-11-05): Minecraft specific ones such as `ToolRule`, `EquipmentSlot`, and `ConsumeEffect` are generated, and ones used all over Typewriter (`RichText`, `Duration`, `Color`, `Sound`) are hand written.

Each field gets a readable Kotlin name in `items.shapes`, next to its name in the game. Nothing is merged: `CustomName` and `ItemName` stay two components, and so do `MaxDamage` and `DamageTaken`.

## Sources

| Source | Gives | Does not give |
| --- | --- | --- |
| Game reports (`--reports`) | All ids, block properties, default item values | Component fields, only samples of them |
| [vanilla-mcdoc](https://github.com/SpyglassMC/vanilla-mcdoc), MIT, exported as JSON | Every field, docs, version ranges, which fields are ids, entities | Default values, except as text in the docs |
| Paper's API, on the compile classpath | The getters and builders a mapping must call | Nine components, anything newer than the compiled Paper |

Measured on 26.2 (schema revision `0ca060a4f`, 2026-10-28):

- 111 of 111 components and 155 of 158 entity types are in the schema. 43 of 49 block entity types are; whether the missing six hold data was not checked.
- 3573 of the 3574 unique default values in the game's reports fit the schema. Those values cover 59 components; the other 52 have no sample.

## End to end

### 1. A Gradle task reads the schema

The Minecraft capability calls `generateItemSources("records")`, and the Paper engine calls it with `"adapters"`. The input is a checked in file, so builds work offline.

### 2. It writes the records, with corrections

The module holds no Paper types, so another engine can use the same records.

```kotlin
@TypewriterType(id = "...")               // hash of "typewritermc:minecraft Consumable"
data class Consumable(
    val time: Duration,                   // consume_seconds in the game
    val animation: UseAnimation,
    val sound: ItemSound,
    val hasParticles: Boolean,
    val effects: List<ConsumeEffect>,
)
sealed interface ConsumeEffect
@TypewriterType(id = "...") data class PlaySound(val sound: Sound) : ConsumeEffect

// An id type, and its name in formulas: minecraft.jukeboxSong.cat
@TypewriterType(id = "...") @JvmInline
value class JukeboxSong(override val key: String) : DomainValue
val Minecraft.jukeboxSong: Domain<JukeboxSong> get() = Domain()
```

Value types inside components split the same way (decided 2026-11-05): Minecraft specific ones such as `ToolRule`, `EquipmentSlot`, and `ConsumeEffect` are generated, and ones used all over Typewriter (`RichText`, `Duration`, `Color`, `Sound`) are hand written.

Each field gets a readable Kotlin name in `items.shapes`, next to its name in the game. Nothing is merged: `CustomName` and `ItemName` stay two components, and so do `MaxDamage` and `DamageTaken`.

## Sources

| Source | Gives | Does not give |
| --- | --- | --- |
| Game reports (`--reports`) | All ids, block properties, default item values | Component fields, only samples of them |
| [vanilla-mcdoc](https://github.com/SpyglassMC/vanilla-mcdoc), MIT, exported as JSON | Every field, docs, version ranges, which fields are ids, entities | Default values, except as text in the docs |
| Paper's API, on the compile classpath | The getters and builders a mapping must call | Nine components, anything newer than the compiled Paper |

Measured on 26.2 (schema revision `0ca060a4f`, 2026-10-28):

- 111 of 111 components and 155 of 158 entity types are in the schema. 43 of 49 block entity types are; whether the missing six hold data was not checked.
- 3573 of the 3574 unique default values in the game's reports fit the schema. Those values cover 59 components; the other 52 have no sample.

## End to end

### 1. A Gradle task reads the schema

The Minecraft capability calls `generateItemSources("records")`, and the Paper engine calls it with `"adapters"`. The input is a checked in file, so builds work offline.

### 2. It writes the records, with corrections

The module holds no Paper types, so another engine can use the same records.

```kotlin
@TypewriterType(id = "...")               // hash of "typewritermc:minecraft Consumable"
data class Consumable(
    val consumeSeconds: Duration? = null, // was Float: the name rule
    val animation: ItemUseAnimation? = null,
    val onConsumeEffects: List<ConsumeEffect>? = null,
)
sealed interface ConsumeEffect            // the 5 effect kinds, from the schema
```

### 3. The existing processor takes over

KSP hands generated files to the next round, so generated records get their SDK like any other type. Hand written code can use them.

### 4. The Paper module generates the adapters

Each component gets a `ComponentAdapter` that reads and writes the form the server saves stacks in. An extension adds its own with `ItemAdapters`.

| Case | Newest Paper | Older Paper |
| --- | --- | --- |
| The shapes do not match the schema of a release | Build error that lists what differs | The same build error |
| The item has a component or field the release lacks | Does not happen | Making the item there is refused with the reason |
| Hand written adapter exists | The generator skips that one | The generator skips that one |

### 5. Hand written always wins

The generator skips a type or adapter that is marked `hand` in `items.shapes`. Its fields stay listed there, so the schema check covers it too.

```kotlin
@TypewriterType(id = CONSUMABLE_TYPE_ID)
data class Consumable(val consumeTime: Duration, val effects: List<ConsumeEffect>)
```

### 6. The shape lock

Records live in the build folder, so a changed record shows no code diff. The checked in file `schema/items.shapes` describes every component and is the input of the generator. People review changes to it, and `ShapeCheck` compares it with the pinned game schema for every supported release.

```
component food Food hand
  nutrition nutrition int[0..]
  saturation saturation float
  can_always_eat canAlwaysEat flag = `false`
```

## Supported versions

Every release from 1.21.4 to the newest is supported, and the newest gets the best support. Nobody has to support each version separately: one shape file says per component and field from which release until which release it exists, from 1.21.4 to 26.3. `cargo xtask e2e oldest-paper` checks the codecs on 1.21.4.

## When Minecraft updates

1. Bump the Paper version and the schema copy (`vanilla-mcdoc.json` with `releases.json`).
2. The build fails and lists what changed.
3. Edit `schema/items.shapes` by hand until the check passes, so the pull request shows every change.
4. A changed or removed field gets a migration in our database, on our terms.
5. The real game test runs on the new version: every record goes through real game classes and back.

## Automatic corrections

This was the plan before the shape file. The generator does not run these rules. They help when writing a new shape by hand.

| Problem | Rule | Measured on 26.2 |
| --- | --- | --- |
| Field name differs from Paper | Exact match, then a contained name: `on_consume_effects` holds `consumeEffects` | 84 of 103 match. 19 left, some because Paper wraps them: `trim` in `armorTrim` |
| Builder differs from getter | Lists use `addX`, and required values go through the factory | 80 of 110 share a name. The rule for the other 30 is untried |
| Seconds and ticks | A name with `seconds` or `ticks` becomes `Duration` | 9 fields, 0 wrong, 2 missed (`duration`, `HuntingCooldown`) |
| Either-or fields | One or many becomes a list; short or full form becomes the full form | Of 43: 23 by rule, 13 become RichText, 7 map to our types in the generator |
| Shape depends on a type field | Becomes a sealed type | `consume_effect` has 5 kinds |
| Defaults | Read from the docs and shown as a hint. The stored value stays null, so it follows the game | 49 of 276 optional fields are readable |
| Stable type ids | Built: a hash of the Kotlin name, so renaming a generated type changes its id and needs a migration | Same on every build |
| Wrong schema | A real value lacks a required field, so the field becomes optional | Fixes `writable_book_content.pages`, the 1 of 3574. Needs the game's values as an input |

## Cost

Measured from the current processor: about 240 generated lines per type, plus 82 per field. This comes from the SDK, so it applies with or without this generator.

| What | Types | Fields | Lines |
| --- | --- | --- | --- |
| Today, `typewriter-api` | | | 7,800 |
| All item components | 170 | 369 | 71,000 |
| Entities, shared groups | 136 | 407 | 66,000 |
| Entities, flat | 165 | 6,802 | 597,000 |

So entity records never flatten: `Sheep` nests its shared groups.

## Not proven

- **The numbers above** came from throwaway scripts, before the generator was built.
- **Entity data** has no generated records yet.
- **Ranges.** Whether our type system can hold `1..99` was not checked.
- **Build time** for the generated lines, in one module that should rarely rebuild.
- **Version diffs in the schema.** A first test found 3 changed components from 1.21.4 to 1.21.5, against 6 measured from game values, because it skipped either-or fields.

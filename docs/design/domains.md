# Domains

> See the [node 10 design](node-10.md) for the current proposal. Use typed per-engine reports and check every intended target. The key-only report and any-engine check below are superseded.

A domain is a type whose valid values live somewhere else: worlds and items on a server, skills in MythicMobs, custom sounds in a resource pack. The code holds no list of them. Three questions have one answer for every domain: list them, does this one exist, and which reporters know it. Decided 2026-11-04 in the layer 10 rough design. It replaces `ReportedId` and the `minecraft` capability root, and builds only on types, providers, stored values, handlers, presentations, search, and checks.

**Built (#684) under other names.** An extension writes a key type, a `ServerReport` with what one server has, a `Reporter` that sends it, and a `Reported` that it registers with `reported(...)`. `fits(...)` adds a check on the facts in a report. The picker, formula completion and the publication check follow from that. A small example is `services/testing/game-bridge` (`GamePapers.kt`, `ReportsGamePaper.kt`). The code below is the first sketch and uses names that do not exist.

## End to end

A creator gives a diamond when a player breaks a block. One id, from the code to the player's inventory.

### 1. Core: two small types

```kotlin
// typewriter-contracts
interface DomainValue { val key: String }

// Unknown values are a warning instead of an error.
interface OpenDomainValue : DomainValue

// No fields. Only exists inside formulas, never stored.
@TypewriterType(id = DOMAIN_TYPE_ID)
class Domain<T : DomainValue>
```

### 2. A capability declares its ids

The root is a top level provider, like `now`. The rest are plain provider properties, the same form as `val Int.seconds`.

```kotlin
@TypewriterType(id = MINECRAFT_TYPE_ID) object Minecraft
val minecraft: Minecraft get() = Minecraft

// Per id type: the value and its name in formulas, side by side.
@TypewriterType(id = ITEM_TYPE_TYPE_ID)
@JvmInline @Serializable
value class ItemType(override val key: String) : DomainValue

val Minecraft.item: Domain<ItemType> get() = Domain()
```

A key is always stored in full, such as `minecraft:diamond`, so there is one spelling. In code, `ItemType.of("diamond")` adds `minecraft:`. In a formula, `minecraft.item.diamond` gives the same value. `mypack:ruby` keeps its namespace, and a Nexo id is just `ruby`.

### 3. The engine reports what it has

An ordinary stored value written by an ordinary handler. Asking for `PaperServer` means it never runs on the panel engine.

```kotlin
data class KnownIds(
    @Key val engine: Engine,
    @Key val type: TypeDefinitionId,
    val ids: Set<String>,
) : Stored

@Transaction
context(tx: Transaction)
fun reportIds(engine: Engine, reports: Map<TypeDefinitionId, Set<String>>) {
    for ((type, ids) in reports) knownIds(engine, type).set(ids)
}

@Rule
fun Added<ContentDelivery>.reportRegistries(server: PaperServer) =
    reportIds(engine, mapOf(
        typeOf<ItemType>() to Registry.ITEM.ids(),
        typeOf<BlockType>() to Registry.BLOCK.ids(),
        // the other registries, then the ids with their own lister
    ))

private fun Registry<*>.ids() = map { it.key().asString() }.toSet()   // "minecraft:diamond"
```

### 4. The creator picks it

One presentation on `DomainValue` binds the concrete field type and the book's engine scope to the [authoring collection](collections.md). Every domain inherits the picker. In plain mode, choosing `diamond` fills the key of an `ItemType`. The field displays the saved key even when the current search excludes it. Keep custom input available and let the domain check explain an unknown value.

### 5. The realm answers the search

Read `KnownIds` through the query graph for the requested type and the engines running the book. Group by the domain's canonical key and keep the reporting engines as detail. If two engines report `diamond`, show one row. If one stops reporting it, update the detail to show where it remains available. Keep `mypack:ruby` distinct from `ruby` under Minecraft's namespace rules.

The picker and formula completion filter that same collection. The check uses the underlying reports independently of any text or result limit. An empty report is evidence that the engine lists no ids. No reports yet gives the warning below. An incomplete read cannot establish that an id is missing.

### 6. Plain value or formula

```kotlin
Var.Value(ItemType("minecraft:diamond"))                     // plain mode: the picker fills it
Var.Computed(Formula("minecraft.item.diamond"))    // formula mode: text only, nothing linked
```

### 7. The checker types the formula

One rule in member lookup, after real members. Any name on a `Domain<T>` calls `T`'s generated constructor and notes the use. It reads no game data, so engines bind formulas without `KnownIds`, and the formula is pure: it works in `PublishScope`, in a `Definition`, and in a `Changes` field, and the realm can evaluate it. Completion after a `Domain<T>` uses the picker's search.

```kotlin
is Domain<T> -> constructorOf(T).call(literal(name)).also {
    uses += DomainUse(at = nameRange, type = T, key = name)
}
```

### 8. The realm check looks for typos

It covers plain values and formula uses, and runs in the query graph, so only affected resources rerun.

```kotlin
object DomainCheck : RealmCheckProvider {
    override fun RealmChecks.register() {
        each(anyResource) { resource ->
            for (use in resource.domainUses()) {
                val engines = enginesRunningBookOf(resource)
                val reported = stored.all<KnownIds>(type = use.type)
                    .filter { it.engine in engines }
                when {
                    reported.isEmpty() -> warning(use.at, "No reports yet")
                    reported.none { use.key in it.ids } -> unknown(use)
                }
            }
        }
    }
}

private fun CheckContext.unknown(use: DomainUse) =
    if (use.isOpen) warning(use.at, "No engine reports ${use.key}")
    else error(use.at, "No engine reports ${use.key}")
```

### 9. The engine runs it

`minecraft.item.diamond` evaluates to `ItemType("minecraft:diamond")`. Only here does it touch a real registry.

```kotlin
@Rule
fun Triggered<GiveItemActionEntry>.give(player: PaperProtagonist, item: Item) {
    player.inventory.addItem(item.toPlatform())
}

fun ItemType.toPlatform(): org.bukkit.inventory.ItemType =
    Registry.ITEM.get(NamespacedKey.fromString(key)!!)
        ?: throw UnknownDomainValue(this)
```

## Any extension

No core change. The picker, completion, check, and formula name all come along.

```kotlin
@TypewriterType(id = MYTHIC_TYPE_ID) object Mythic
val mythic: Mythic get() = Mythic

@TypewriterType(id = MYTHIC_SKILL_TYPE_ID)
@JvmInline @Serializable
value class MythicSkill(override val key: String) : DomainValue

val Mythic.skill: Domain<MythicSkill> get() = Domain()

@Rule
fun Added<ContentDelivery>.reportSkills(mythic: MythicBukkit) =
    reportIds(engine, mapOf(typeOf<MythicSkill>() to mythic.skillNames()))
```

```
mythic.skill.fireball
```

## When things go differently

| Case | What happens |
| --- | --- |
| Fresh install, no engines yet | A warning. Formulas still type check and the id can be saved. |
| Typo: `minecraft.item.diamnd` | An error that blocks publish, with the same text in a plain field. |
| Engine offline | Its `KnownIds` stay, so search and check keep working. |
| Engine removed | Its identity ends, so its `KnownIds` end. |
| Two server versions | The check judges every server that runs the book on its own. A value that one server lacks blocks publication and names that server, or only warns when just running the formula can tell whether the value is used there. The picker shows "only paper-1". The other engine gets a typed failure at run time. |
| Custom pack sound | `SoundEvent : OpenDomainValue`, so a warning only. A creator can name it: `Definition "boom" = minecraft.sound.`mypack:boom``. |
| Computed id | `world("arena_${n}")` makes the key and adds `minecraft:` when it has no namespace. It is unchecked and can fail at run time. |
| World loads at run time | The `Reporter` sends a new complete report, which replaces the old one. |

## What it does not cover

- **Online players.** An offline player is not an error, the realm cannot read mirrors, and the value is a `Protagonist`. The layer 9 picker stays.
- **`Ref`.** Links have rename and delete rules.
- **Closed enums.** They stay as they are.
- **Item defaults and tag members.** `item[Food]` and tag checks declare `context(engine: Engine)`, which makes them Live. Live reads already travel with a `Changes` write.
- **Editor shapes per id.** `GameRule` value types and `BlockState` properties need facts per id. Built: a report can hold facts per id, such as `GameRuleFacts` and `BlockFacts`.

## Sources other than engines

The key is an `Engine` today. Asset ids and realm known names (server names from the topology) fit once something reports them; that needs the key to be a reporter. Decided with assets (layer 20), not here.

## Not proven

- **Measured:** the largest sets in the 1.21.4 API are 1651 sounds, 1385 items, and 1095 blocks. 21 of the 33 registry id types are Paper registries; the other 12 need their own lister.

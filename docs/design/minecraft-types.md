# Minecraft value types

> **Built (#684):** space, keys, items with their components, and what servers report. The code is in the Minecraft capability (`services/runtime/engine/capabilities/minecraft`) and is right where a sketch below differs. The other values in the inventory are not built. Keep the value inventory. The new item, version and formula decisions supersede the corresponding sketches below.

Value types that Minecraft capabilities and Paper extensions use in entry fields, formulas, and stored data. They live under the Minecraft capability; core primitives never depend on them (see [overview.md](overview.md)). Build order: layer 10 in [closed-beta-roadmap.md](closed-beta-roadmap.md).

## Type identity

Every type uses a generated id like every other Typewriter type: a UUIDv7 as 32 hex digits in a constant (`const val WORLD_TYPE_ID = "019d..."`, the same pattern as `COLOR_TYPE_ID` in `VisualValues.kt`), plus `revision` (default 1). Namespaced strings such as `minecraft:world` are never type ids.

## Space: world, vector, rotation

Spatial data has three parts: a **world**, a **vector** (x, y, z), and a **rotation** (yaw, pitch). Different uses need different combinations, so there is one exact type per real combination. An entry field always asks for exactly the type it needs; nothing in it is optional, and the panel shows exactly those parts (a particle field has no rotation to fill in).

| Type | Parts | Example use |
| --- | --- | --- |
| `Vec3` | vector | velocity, offsets, particle spread |
| `BlockVec` | whole number vector | a block offset |
| `Rotation` | rotation | "look in this direction" cue |
| `Pose` | vector + rotation | a facing at an offset; camera points use `Position` ([scenes.md](scenes.md#3-camera-kinds)) |
| `Location` | world + vector | particle spot, sound location, region center |
| `BlockLocation` | world + whole number vector | fake block, block events |
| `Position` | world + vector + rotation | teleport, NPC spawn |

A combination without a real use (world + rotation) gets no type until something needs it; adding one is a single data class.

### World

```kotlin
@JvmInline
@Serializable
@TypewriterType(id = WORLD_TYPE_ID)
value class World(val key: String) // "minecraft:overworld", "myserver:arena"
```

A world is identified by its namespaced key (Paper `World.getKey()`), not by UUID or name. A UUID changes when a world is copied to another server, which breaks templates and multi server setups; a key is stable and readable. Each server reports its worlds in a `WorldReport`, a reference to a key that no engine reports is a publication check diagnostic, and the panel edits it with the shared picker.

### Part interfaces

Each part is a sealed interface: `InWorld`, `HasVector`, `HasRotation` and `HasBlock`. `WorldPoint` is any place with a world and a vector, so a `Location` or a `Position`. An implementation returns its own type from functions such as `withWorld`.

In the catalog the part interfaces are open records; the exact types list them in `parents`. An entry field uses one as its type only where every value with that part will do, as a teleport takes any `WorldPoint`, so the polymorphic form picker never appears for spatial fields. Formula functions may take them.

### Exact types

Exact types are flat data classes, so the generated `copy` works per field and returns the same type. Each implements one line per part:

```kotlin
@Serializable
@TypewriterType(id = LOCATION_TYPE_ID)
data class Location(
    override val world: World,
    override val x: Double,
    override val y: Double,
    override val z: Double,
) : InWorld<Location>, HasVector<Location> {
    override fun withWorld(world: World) = copy(world = world)
    override fun withVector(x: Double, y: Double, z: Double) = copy(x = x, y = y, z = z)
}

@Serializable
@TypewriterType(id = POSITION_TYPE_ID)
data class Position(
    override val world: World,
    override val x: Double,
    override val y: Double,
    override val z: Double,
    override val yaw: Float,
    override val pitch: Float,
) : InWorld<Position>, HasVector<Position>, HasRotation<Position> {
    override fun withWorld(world: World) = copy(world = world)
    override fun withVector(x: Double, y: Double, z: Double) = copy(x = x, y = y, z = z)
    override fun withRotation(yaw: Float, pitch: Float) = copy(yaw = yaw, pitch = pitch)
}
```

`Vec3`, `BlockVec`, `Rotation`, `Pose`, and `BlockLocation` follow the same pattern.

### Operations

Written once against the part interfaces; chaining keeps the type:

```kotlin
fun <S : HasVector<S>> S.add(x: Double = 0.0, y: Double = 0.0, z: Double = 0.0): S =
    withVector(this.x + x, this.y + y, this.z + z)
operator fun <S : HasVector<S>> S.plus(v: Vector): S = add(v.x, v.y, v.z)
fun <S : HasVector<S>> S.lerp(to: Vector, t: Double): S = ...
fun <S> S.lookAt(target: Vector): S where S : HasVector<S>, S : HasRotation<S> = ...

spawn.copy(y = 64.0).add(z = 2.0).withWorld(arena) // a Location
```

Switching between types is explicit, through plain properties and functions:

```kotlin
position.location     // drop the rotation
location.with(rotation) // a Position
location.block        // a BlockLocation (floor)
blockLocation.center  // a Location
```

### Distance

Distance between values that have a world respects the world: values in different worlds have no distance, as in legacy (`Position.kt` on `origin/develop`).

```kotlin
fun Vec3.distance(other: Vec3): Double
fun WorldPoint.distance(other: WorldPoint): Double?   // null across worlds
fun Vec3.isInRange(other: Vec3, range: Double): Boolean
fun WorldPoint.isInRange(other: WorldPoint, range: Double): Boolean   // false across worlds
```

`SpatialFormulaTest` proves these in formulas.

In a formula:

```
protagonist.position.isInRange(npc_spot, 5)
spawn.copy(y = 64).add(z = 2)
```

### Panel

Each exact type has its own editor showing exactly its parts. The panel can fill exactly those parts from the player. The Teleport Action to a `Location` keeps the way the player faces. Both are built. Going to a place from its editor, by teleport or highlight, is not built (layer 25).

## Items

Building an item and recognizing an item are separate jobs with separate tools.

### Item forms

`Item` is an open interface; each item source is one form. The panel switches forms through the existing union editor.

```kotlin
interface Item { val amount: Int }

@TypewriterType(id = MINECRAFT_ITEM_TYPE_ID)
data class MinecraftItem(
    val type: ItemType,
    override val amount: Int = 1,
    val components: ItemComponents = Inherited(), // or Exact(components)
) : Item

// Nexo extension: Nexo owns the item's look and behavior
data class NexoItem(val id: NexoItemId, override val amount: Int = 1) : Item
```

A real stack read from the game is a `FoundItem`. Its `stack` is always a `MinecraftItem`, and its `plugin` is the form of the plugin that recognises it, such as a `NexoItem`. Copying a stack that Typewriter cannot fully represent is refused with every reason, and nothing is dropped. Legacy `SerializedItem` (Bukkit bytes) does not exist: everything an item carries is a typed component.

### Components

`ItemComponent` is an open interface; any extension adds components through catalog `parents`. Each component is a small, complete record.

```kotlin
interface ItemComponent

data class CustomName(val text: RichText) : ItemComponent
data class Lore(val lines: List<RichText>) : ItemComponent
data class Consumable(val time: Duration, val animation: UseAnimation, val sound: ItemSound, val hasParticles: Boolean, val effects: List<ConsumeEffect>) : ItemComponent
data class Food(val nutrition: Int, val saturation: Float, val canAlwaysEat: Boolean) : ItemComponent
data class UseCooldown(val time: Duration, val group: NamespacedKey?) : ItemComponent
data class MaxDamage(val amount: Int) : ItemComponent
data class CustomData(val tags: Nbt.Compound) : ItemComponent
```

- A component appears at most once per item. `with(x)` replaces the component of the same type.
- Reading a component gives only what the item says itself. It is null when the item follows a default, which only a server knows. A `FoundItem` carries those defaults in `defaults`. `without(Food)` stores a removal, so defaults can be removed.
- Components follow Minecraft's composable split (an edible item is `Consumable` + `Food`) and have readable Kotlin field names, which `items.shapes` maps to the names in the game ([generated types](generated-types.md)). The game's own split is kept, so there is a `CustomName` and an `ItemName`, a `MaxDamage` and a `DamageTaken`, and an `Enchantments` and a `StoredEnchantments`.
- Typewriter owns its item data (decided 2026-11-04): every component is a typed record, converted at the bridge. There is no serialized item form and no raw component, unlike legacy `SerializedItem`, so the field set and migrations stay in our hands, in our database, on our terms. This costs a record and a mapping per component, which [generated types](generated-types.md) write for us.
- Layer 10 builds a record for every component of the game version the plan targets, with the value types they need, so none are left for later (decided 2026-11-04). New ones from new game versions are ordinary follow up work. A component without a record is not supported yet: copying an item that has one is refused with the reason.
- The Minecraft capability owns the mapping from components to Minecraft data components (measured: 67 on 1.21.4, 111 on 26.2; Paper's typed API has 59 and 102 of them, and is marked experimental). The Paper engine reads and writes every component through the form the server saves stacks in, since Paper's typed API misses some. On 26.2 that means nine components: `additional_trade_cost`, `bees`, `block_entity_data`, `bucket_entity_data`, `creative_slot_lock`, `custom_data`, `debug_stick_state`, `entity_data`, and `lock`. The game never saves `creative_slot_lock`, `additional_trade_cost`, and `map_post_processing`, so those three have no record. `entity_data`, `bucket_entity_data`, and `block_entity_data` get real records per entity and block entity from the same generator. `custom_data` holds whatever a plugin put there, so `CustomData` is a typed tree of `Nbt` (byte, short, int, long, float, double, string, three arrays, list, compound), decided 2026-11-05. It keeps the whole component, so capturing another plugin's item loses nothing, and Bukkit's tags live inside it. `Sheep.data` and block predicates use the same tree.
- Item behavior ("on use, do X") is not part of the item: it is an event with a match formula.

### Recognizing items

Matching is a formula over an item, through formula function types:

```kotlin
val matches: Var<(item: FoundItem) -> Boolean, InteractionContext>
```

```
item.stack.type == minecraft.item.diamond
item.stack.customData?.text("quest") == "lost_key"   // reads a tag inside CustomData
item.isLike(reward_item)                              // same item, amount ignored
inventory.count { it.isLike(reward_item) } >= 5
```

## Types still to design

Every registry id in the table below is built as a key type, and servers report which keys they have. Of the other values, `BlockState`, `Direction`, `GameMode`, `Hand`, `PotionEffect`, `RichText`, `NamespacedKey` and `AttributeModifier` exist. `DyeColor`, `EquipmentSlot`, `UseAnimation`, `RarityTier`, `FireworkBurst`, `Box`, `Sphere`, `Transform` and `Quaternion` exist too. The rest, such as `Sound`, `Particle`, `Title`, `BossBar` and `Region`, is not designed. `ItemSound` covers only the sound inside an item component, and a `Region` can build on `Box` and `Sphere`. The two shapes have no world, so check the world separately, and come with formulas such as `boxBetween(a, b)` and `protagonist.position.vector in box`. A polygon, a shape with a world, the spatial index and the editor are not built. Each lands in the first layer whose demo needs it.

Inventory of Minecraft values that need their own typed value in entry fields, formulas, stored data, or events, including ones legacy never had. Each row is designed later; this list fixes only the name and the reason. **(R)** marks a registry id: valid values are data driven per server and version, so the type is a [domain](domains.md) (servers report them; one shared picker and check). Legacy is `origin/develop` (`engine/`, `extensions/`).

### Registry ids

| Type | What it is | Why we need it | Hard part | Legacy had it |
| --- | --- | --- | --- | --- |
| `ItemType` (R) | item kind | item form, item checks | changes every version | yes (`Material`) |
| `BlockType` (R) | block kind without state | "player breaks any oak log" | changes every version | partial (`Material`) |
| `EntityType` (R) | entity kind | spawn check, kill objective | variant data differs per type | yes |
| `SoundEvent` (R) | sound id | play a sound | custom sounds from resource packs are not in the registry | yes (`SoundId`) |
| `ParticleType` (R) | particle id | particle effect | options differ per particle (see `Particle`) | yes (enum only) |
| `PotionEffectType` (R) | status effect id | give speed | changes every version | yes |
| `Potion` (R) | potion recipe id (`strong_swiftness`) | potion item component | data driven | no |
| `Enchantment` (R) | enchantment id | `Enchantments` component, checks | data driven per server (datapacks) | no |
| `Attribute` (R) | attribute id (`max_health`) | attribute modifier on item or player | changes every version | no |
| `DamageType` (R) | damage source kind | "player dies from fall" | data driven per server | partial (`DamageCause`) |
| `Biome` (R) | biome id | "player enters a desert" | data driven per server | partial |
| `Dimension` (R) | dimension type id | world rules by dimension | data driven; distinct from `World` | no |
| `Structure` (R) | structure id | "player enters a village" | data driven; needs world query | no |
| `Advancement` (R) | advancement id | grant or check advancement | data driven per server | no |
| `Recipe` (R) | recipe id | unlock or detect craft | data driven per server | no |
| `LootTable` (R) | loot table id | reward from a table | data driven per server | no |
| `ItemTag` (R) | item tag (`#logs`) | match any log in a formula | data driven; content changes per version | no |
| `BlockTag` (R) | block tag | "break any ore" | data driven | no |
| `EntityTypeTag` (R) | entity type tag | "kill any undead" | data driven | no |
| `GameRule` (R) | game rule id with typed value | set `doDaylightCycle` per world | value type differs per rule (boolean or int) | no |
| `Statistic` (R) | statistic id | "walked 1000 blocks" | nested: statistic type plus target | no |
| `VillagerProfession` (R) | profession id | NPC villager look | changes every version | yes |
| `VillagerType` (R) | villager biome skin | NPC villager look | data driven | yes |
| `PaintingVariant` (R) | painting motive | display or reward | data driven per server | no |
| `TrimPattern` (R) | armor trim pattern | armor component | data driven | no |
| `TrimMaterial` (R) | armor trim material | armor component | data driven | no |
| `BannerPattern` (R) | banner pattern id | banner component | data driven | no |
| `JukeboxSong` (R) | music disc song | `JukeboxPlayable` component | data driven | yes (component) |
| `Instrument` (R) | goat horn sound | instrument component | data driven | no |
| `CatVariant`, `WolfVariant`, `FrogVariant`, ... (R) | one type per mob variant registry | NPC look | Paper has one registry per mob; grows each version | partial (per mob enums) |
| `Font` (R) | font id | rich text font | resource pack defined; not a server registry | no |
| `ItemModel` (R) | item model id | `ItemModel` component | resource pack defined | yes (component) |
| `DialogId` (R) | data driven dialog | open a datapack dialog | new (1.21.6); data driven | no |

### World and blocks

| Type | What it is | Why we need it | Hard part | Legacy had it |
| --- | --- | --- | --- | --- |
| `BlockState` | block type plus property values | fake block, block display, block event match | properties per block change every version; per property conditional fields | partial (`Material` only) |
| `BlockStateMatch` | block type plus a subset of properties | "any lit furnace" | partial match semantics | no |
| `Direction` | six faces | sign facing, block face clicked | none | yes |
| `Region` | shaped area in a world (box, sphere, polygon) | area enter and leave | panel editing in 3D; spatial index | partial (extensions) |
| `Weather` | clear, rain, thunder | per player weather | per player versus world | yes (`WeatherType`) |
| `TimeOfDay` | world ticks in a day | per player time, time window checks | ticks versus clock time | yes (`GameTimeRange`) |
| `WorldBorder` | center, size, warning, damage | per player border cinematic | per player border is packet only | yes (segment) |
| `Difficulty` | peaceful to hard | world rule checks | none | no |
| `Heightmap` | surface kind | "highest block" queries | rarely needed | no |

### Entities

| Type | What it is | Why we need it | Hard part | Legacy had it |
| --- | --- | --- | --- | --- |
| `GameMode` | survival, creative, adventure, spectator | set or check mode | none | partial (internal) |
| `EquipmentSlot` | hand, offhand, armor, body, saddle | equipment data, events | slots grow per version | yes |
| `Hand` | main or off hand | interact events | none | yes (`HoldingHand`) |
| `EntityPose` | standing, sneaking, swimming, sleeping | NPC pose | grows per version | yes |
| `Skin` | texture value plus signature | NPC skin | signing; fetching from Mojang | yes (`SkinProperty`) |
| `PlayerProfile` | uuid, name, skin | head item, NPC identity | lookup and caching | partial |
| `EntityData` | per entity type settable data | NPC look (sheep color, slime size) | per entity type conditional fields; changes every version | yes (about 90 data classes) |
| `AttributeModifier` | attribute, amount, operation, slot | item and player stats | operation and slot groups | no |
| `DisplayTransform` | translation, scale, rotation (quaternions) | display entity cinematics | quaternion editing; needs panel preview | partial |
| `Billboard` | fixed, vertical, horizontal, center | display entities | none | yes |
| `Brightness` | block and sky light | display entities | none | yes |
| `ArmSwing` | swing animation | NPC animation | none | yes |
| `Team` | scoreboard team id | glow color, name tag rules | per player teams via packets | no |

### Effects and visuals

| Type | What it is | Why we need it | Hard part | Legacy had it |
| --- | --- | --- | --- | --- |
| `Sound` | sound event, source, volume, pitch, seed | play, stop, item `Consumable` | custom ids; per player versus world | yes |
| `SoundSource` | master, music, records, ambient | volume channel | none | yes (`Source`) |
| `Particle` | particle type plus options | particle effect | options per type: dust (color, scale), block, item, vibration, trail, entity effect color; changes every version | partial (no options) |
| `PotionEffect` | type, amplifier, duration, ambient, particles, icon | give or check an effect | infinite duration | yes (segment) |
| `FireworkEffect` | shape, colors, fade colors, trail, twinkle | fireworks cinematic, item component | lists of colors | partial |
| `DyeColor` | sixteen dye colors | sheep, beds, banners | maps to `Color` for some uses | yes |
| `ScreenEffect` | camera overlay (pumpkin, freeze, blindness) | cinematic overlays | some are effects, some packets | partial (segments) |

### Text and UI

| Type | What it is | Why we need it | Hard part | Legacy had it |
| --- | --- | --- | --- | --- |
| `RichText` | a MiniMessage string, see [text templates](formula-language.md#text-templates) | messages, names, lore | panel preview | yes (MiniMessage string) |
| `ClickAction` | open url, run command, copy, show dialog, custom | dialogs | action set grows per version | partial |
| `TextColor` | named or hex text color | text, teams, glowing | named versus hex | partial (`Color`) |
| `Title` | title, subtitle, fade in, stay, fade out | title cue | times as `Duration` | yes |
| `BossBar` | text, progress, color, overlay, flags | progress display | color and overlay enums | yes (parts) |
| `ScoreboardSidebar` | objective title plus lines | sidebar display | per player, number format | partial |
| `ObjectiveCriteria` | scoreboard criterion | vanilla scoreboard link | data driven names | no |
| `DisplaySlot` | sidebar, list, below name | scoreboard placement | team colored sidebars | no |
| `MenuType` | chest rows, anvil, hopper, crafter | custom menus | per type slot layout | partial (`InventoryType`) |
| `Dialog` | native dialog screen: notice, confirmation, multi action, inputs | quest choices, input forms | new (1.21.6); input kinds and actions grow per version; needs panel preview | no |
| `Toast` | advancement style popup | quest notifications | needs a fake advancement | no |
| `WaypointStyle` (R) | locator bar style | quest marker on the locator bar | new (1.21.6); data driven | no |
| `KeyBind` | client key id (`key.jump`) | "press [jump]" in text | client side only | no |
| `TabListEntry` | header, footer, entry name | tab list display | per player | no |

### Gameplay and rules

| Type | What it is | Why we need it | Hard part | Legacy had it |
| --- | --- | --- | --- | --- |
| `Command` | command line to run | run as console or player | placeholders; validation | yes (string) |
| `Permission` | permission node | gate content | provider plugins | yes |
| `InteractAction` | left or right click, on block or air | interact events | none | yes |
| `ItemUseAnimation` | eat, drink, block, bow, spear | `Consumable` component | grows per version | no |
| `ExperienceAmount` | levels or points | reward, check | levels versus points | no |
| `Damage` | amount plus damage type and source | damage action, death events | source entity optional | partial |

### Other

| Type | What it is | Why we need it | Hard part | Legacy had it |
| --- | --- | --- | --- | --- |
| `NamespacedKey` | generic `namespace:path` | data container keys, custom ids | which registry it points to | yes |
| `ResourcePack` | pack url, hash, prompt | send a pack | hash and per player status | no |

## Open

- `Sound` and `Particle` as values with their options are not designed yet. Their ids are built. Validity, the picker, and the check are decided: [domains.md](domains.md).

@file:Suppress("UnstableApiUsage")

package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.key.Advancement
import com.typewritermc.engine.minecraft.key.Attribute
import com.typewritermc.engine.minecraft.key.AttributeTag
import com.typewritermc.engine.minecraft.key.BannerPattern
import com.typewritermc.engine.minecraft.key.BannerPatternTag
import com.typewritermc.engine.minecraft.key.Biome
import com.typewritermc.engine.minecraft.key.BlockTag
import com.typewritermc.engine.minecraft.key.BlockType
import com.typewritermc.engine.minecraft.key.CatSoundVariant
import com.typewritermc.engine.minecraft.key.CatVariant
import com.typewritermc.engine.minecraft.key.ChickenSoundVariant
import com.typewritermc.engine.minecraft.key.ChickenVariant
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.CowSoundVariant
import com.typewritermc.engine.minecraft.key.CowVariant
import com.typewritermc.engine.minecraft.key.DamageType
import com.typewritermc.engine.minecraft.key.DamageTypeTag
import com.typewritermc.engine.minecraft.key.DialogId
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.EnchantmentTag
import com.typewritermc.engine.minecraft.key.EntityType
import com.typewritermc.engine.minecraft.key.EntityTypeTag
import com.typewritermc.engine.minecraft.key.FrogVariant
import com.typewritermc.engine.minecraft.key.GameRule
import com.typewritermc.engine.minecraft.key.Instrument
import com.typewritermc.engine.minecraft.key.ItemModel
import com.typewritermc.engine.minecraft.key.ItemTag
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.key.JukeboxSong
import com.typewritermc.engine.minecraft.key.JukeboxSongTag
import com.typewritermc.engine.minecraft.key.KeyKind
import com.typewritermc.engine.minecraft.key.MapDecorationType
import com.typewritermc.engine.minecraft.key.PaintingVariant
import com.typewritermc.engine.minecraft.key.ParticleType
import com.typewritermc.engine.minecraft.key.PigSoundVariant
import com.typewritermc.engine.minecraft.key.PigVariant
import com.typewritermc.engine.minecraft.key.Potion
import com.typewritermc.engine.minecraft.key.PotionEffectType
import com.typewritermc.engine.minecraft.key.PotionEffectTypeTag
import com.typewritermc.engine.minecraft.key.PotionTag
import com.typewritermc.engine.minecraft.key.PotteryPattern
import com.typewritermc.engine.minecraft.key.Recipe
import com.typewritermc.engine.minecraft.key.SoundEvent
import com.typewritermc.engine.minecraft.key.Statistic
import com.typewritermc.engine.minecraft.key.Structure
import com.typewritermc.engine.minecraft.key.TrimMaterial
import com.typewritermc.engine.minecraft.key.TrimMaterialTag
import com.typewritermc.engine.minecraft.key.TrimPattern
import com.typewritermc.engine.minecraft.key.TrimPatternTag
import com.typewritermc.engine.minecraft.key.VillagerProfession
import com.typewritermc.engine.minecraft.key.VillagerType
import com.typewritermc.engine.minecraft.key.VillagerTypeTag
import com.typewritermc.engine.minecraft.key.WolfSoundVariant
import com.typewritermc.engine.minecraft.key.WolfVariant
import com.typewritermc.engine.minecraft.key.ZombieNautilusVariant
import com.typewritermc.engine.minecraft.server.BlockTagFacts
import com.typewritermc.engine.minecraft.server.EnchantmentFacts
import com.typewritermc.engine.minecraft.server.EntityTypeTagFacts
import com.typewritermc.engine.minecraft.server.GameRuleFacts
import com.typewritermc.engine.minecraft.server.GameRuleValue
import com.typewritermc.engine.minecraft.server.ItemTagFacts
import com.typewritermc.engine.minecraft.server.RegistryReport
import com.typewritermc.engine.minecraft.server.ReportRegistries
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Reporter
import io.papermc.paper.datacomponent.DataComponentTypes
import io.papermc.paper.registry.RegistryAccess
import io.papermc.paper.registry.RegistryKey
import kotlinx.coroutines.flow.Flow
import org.bukkit.Keyed
import org.bukkit.Registry
import org.bukkit.Server
import org.bukkit.plugin.Plugin
import org.bukkit.scoreboard.Criteria
import org.bukkit.Statistic as BukkitStatistic

/**
 * Reports what this Paper has of every kind of key but its worlds, items and blocks. It cannot tell of some kinds, so those
 * stay unknown: Paper has no list of dimension types, block entity types, block transformers and number providers, and of
 * loot tables only the ones the game comes with, while fonts, waypoint styles and equipment models are in the resource packs
 * of the players. A game from before game rules had a registry knows them by names such as `doDaylightCycle`, which are no
 * keys, so there they are unknown as well.
 */
class PaperRegistries(
    private val paper: PaperEvents,
    private val plugin: Plugin,
) : Reporter<RegistryReport> {
    override fun reports(engine: Engine): Flow<RegistryReport> =
        paper.afterEachReload("registry") {
            val keys = LinkedHashMap<String, Set<String>>()
            // One kind a tick, since some have over a thousand keys.
            for ((kind, list) in LISTS) {
                plugin.onMainThread { list(plugin.server) }?.let { keys[kind.label] = it.sorted().toSet() }
            }
            RegistryReport(
                engine = engine,
                keys = keys,
                itemTags = plugin.onMainThread { tags({ RegistryKey.ITEM }, ItemTag, ItemType, ::ItemTagFacts) },
                blockTags = plugin.onMainThread { tags({ RegistryKey.BLOCK }, BlockTag, BlockType, ::BlockTagFacts) },
                entityTypeTags =
                    plugin.onMainThread { tags({ RegistryKey.ENTITY_TYPE }, EntityTypeTag, EntityType, ::EntityTypeTagFacts) },
                enchantments =
                    plugin.onMainThread {
                        described({ RegistryKey.ENCHANTMENT }, Enchantment) { EnchantmentFacts(it.startLevel, it.maxLevel) }
                    },
                gameRules =
                    plugin.onMainThread {
                        described({ RegistryKey.GAME_RULE }, GameRule) { GameRuleFacts(ruleValue(it.type)) }
                    },
            )
        }

    override fun write(
        report: RegistryReport,
        run: String,
    ): GuardedWrite = ReportRegistries(report, run)
}

/** How to list the keys of each kind. A list is null when this release of Paper cannot list that kind. */
private val LISTS: List<Pair<KeyKind<*>, (Server) -> Iterable<String>?>> =
    listOf(
        EntityType listedBy registry { RegistryKey.ENTITY_TYPE },
        ParticleType listedBy registry { RegistryKey.PARTICLE_TYPE },
        PotionEffectType listedBy registry { RegistryKey.MOB_EFFECT },
        Potion listedBy registry { RegistryKey.POTION },
        Attribute listedBy registry { RegistryKey.ATTRIBUTE },
        DamageType listedBy registry { RegistryKey.DAMAGE_TYPE },
        Biome listedBy registry { RegistryKey.BIOME },
        Structure listedBy registry { RegistryKey.STRUCTURE },
        VillagerProfession listedBy registry { RegistryKey.VILLAGER_PROFESSION },
        VillagerType listedBy registry { RegistryKey.VILLAGER_TYPE },
        PaintingVariant listedBy registry { RegistryKey.PAINTING_VARIANT },
        TrimPattern listedBy registry { RegistryKey.TRIM_PATTERN },
        TrimMaterial listedBy registry { RegistryKey.TRIM_MATERIAL },
        BannerPattern listedBy registry { RegistryKey.BANNER_PATTERN },
        JukeboxSong listedBy registry { RegistryKey.JUKEBOX_SONG },
        Instrument listedBy registry { RegistryKey.INSTRUMENT },
        DialogId listedBy registry { RegistryKey.DIALOG },
        ComponentType listedBy registry { RegistryKey.DATA_COMPONENT_TYPE },
        CatVariant listedBy registry { RegistryKey.CAT_VARIANT },
        ChickenVariant listedBy registry { RegistryKey.CHICKEN_VARIANT },
        CowVariant listedBy registry { RegistryKey.COW_VARIANT },
        FrogVariant listedBy registry { RegistryKey.FROG_VARIANT },
        PigVariant listedBy registry { RegistryKey.PIG_VARIANT },
        WolfVariant listedBy registry { RegistryKey.WOLF_VARIANT },
        ZombieNautilusVariant listedBy registry { RegistryKey.ZOMBIE_NAUTILUS_VARIANT },
        CatSoundVariant listedBy registry { RegistryKey.CAT_SOUND_VARIANT },
        ChickenSoundVariant listedBy registry { RegistryKey.CHICKEN_SOUND_VARIANT },
        CowSoundVariant listedBy registry { RegistryKey.COW_SOUND_VARIANT },
        PigSoundVariant listedBy registry { RegistryKey.PIG_SOUND_VARIANT },
        WolfSoundVariant listedBy registry { RegistryKey.WOLF_SOUND_VARIANT },
        SoundEvent listedBy registry { RegistryKey.SOUND_EVENT },
        MapDecorationType listedBy registry { RegistryKey.MAP_DECORATION_TYPE },
        PotteryPattern listedBy registry { RegistryKey.DECORATED_POT_PATTERN },
        AttributeTag listedBy tagsOf { RegistryKey.ATTRIBUTE },
        BannerPatternTag listedBy tagsOf { RegistryKey.BANNER_PATTERN },
        DamageTypeTag listedBy tagsOf { RegistryKey.DAMAGE_TYPE },
        EnchantmentTag listedBy tagsOf { RegistryKey.ENCHANTMENT },
        JukeboxSongTag listedBy tagsOf { RegistryKey.JUKEBOX_SONG },
        PotionEffectTypeTag listedBy tagsOf { RegistryKey.MOB_EFFECT },
        PotionTag listedBy tagsOf { RegistryKey.POTION },
        TrimMaterialTag listedBy tagsOf { RegistryKey.TRIM_MATERIAL },
        TrimPatternTag listedBy tagsOf { RegistryKey.TRIM_PATTERN },
        VillagerTypeTag listedBy tagsOf { RegistryKey.VILLAGER_TYPE },
        Advancement listedBy { server -> server.advancementIterator().keys() },
        Recipe listedBy { server -> server.recipeIterator().keys() },
        Statistic listedBy { Registry.STATISTIC.mapNotNull { it.gameKey() } },
        ItemModel listedBy { Registry.ITEM.mapNotNull { it.getDefaultData(DataComponentTypes.ITEM_MODEL)?.asString() } },
    )

private infix fun KeyKind<*>.listedBy(list: (Server) -> Iterable<String>?) = this to list

private fun <T : Keyed> registry(key: () -> RegistryKey<T>): (Server) -> Iterable<String>? =
    {
        // The oldest Paper cannot stream the keys themselves.
        registryOf(key)?.let { values -> values.map { values.getKeyOrThrow(it).asString() } }
    }

private fun <T : Keyed> tagsOf(key: () -> RegistryKey<T>): (Server) -> Iterable<String>? =
    {
        registryOf(key)?.let { values -> ifSupported { values.tags } }?.map { it.tagKey().key().asString() }
    }

private fun <T : Keyed> registryOf(key: () -> RegistryKey<T>): Registry<T>? =
    ifReleased(key)?.let { RegistryAccess.registryAccess().getRegistry(it) }

/** The constant [read] gives, or null when the game this Paper runs is older than it. */
internal fun <T : Any> ifReleased(read: () -> T): T? {
    try {
        return read()
    } catch (_: NoSuchFieldError) {
        return null
    }
}

/** What [read] gives, or null when the registry it reads does not support that, as Paper says of the tags of some. */
internal fun <T : Any> ifSupported(read: () -> T): T? {
    try {
        return read()
    } catch (_: UnsupportedOperationException) {
        return null
    }
}

/** What is in each tag of [registry], with the tags inside it already taken apart, or null when this Paper cannot say. */
private fun <T : Keyed, K : Any, M : Any, F> tags(
    registry: () -> RegistryKey<T>,
    tag: KeyKind<K>,
    member: KeyKind<M>,
    facts: (Set<M>) -> F,
): Map<K, F>? =
    registryOf(registry)
        ?.let { values -> ifSupported { values.tags } }
        ?.sortedBy { it.tagKey().key().asString() }
        ?.associate { found ->
            val members = found.values().map { it.key().asString() }.sorted()
            tag.of(found.tagKey().key().asString()) to facts(members.mapTo(LinkedHashSet<M>()) { member.of(it) })
        }

/** The [facts] of each value of [registry], or null when the game this Paper runs is older than the registry. */
private fun <T : Keyed, K : Any, F> described(
    registry: () -> RegistryKey<T>,
    kind: KeyKind<K>,
    facts: (T) -> F,
): Map<K, F>? {
    val values = registryOf(registry) ?: return null
    return values
        .map { values.getKeyOrThrow(it).asString() to facts(it) }
        .sortedBy { it.first }
        .associate { (key, said) -> kind.of(key) to said }
}

/** What a rule holds whose value has this Java [type]. */
internal fun ruleValue(type: Class<*>): GameRuleValue =
    when (type.kotlin) {
        Boolean::class -> GameRuleValue.TrueOrFalse
        Int::class -> GameRuleValue.WholeNumber
        else -> GameRuleValue.Other
    }

/** The keys of these, without those that have none, such as a recipe a plugin made outside the registry. */
private fun Iterator<*>.keys(): List<String> = asSequence().filterIsInstance<Keyed>().map { it.key().asString() }.toList()

/**
 * The key the game has for this statistic, or null for one the game counts per item, block or entity instead. Bukkit's own
 * keys are the names of its constants, such as `play_one_minute` for `play_time`.
 */
private fun BukkitStatistic.gameKey(): String? = if (isSubstatistic) null else statisticKey(Criteria.statistic(this).name)

/** The key in the name the game gives the scoreboard [criterion] of a statistic, or null when it is not one of a single count. */
internal fun statisticKey(criterion: String): String? =
    criterion
        .takeIf { it.startsWith(COUNTED_ONCE) }
        ?.removePrefix(COUNTED_ONCE)
        ?.replaceFirst('.', ':')

private const val COUNTED_ONCE = "minecraft.custom:"

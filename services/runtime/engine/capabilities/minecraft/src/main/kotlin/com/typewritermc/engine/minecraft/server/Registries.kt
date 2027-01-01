package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.key.Advancement
import com.typewritermc.engine.minecraft.key.Attribute
import com.typewritermc.engine.minecraft.key.AttributeTag
import com.typewritermc.engine.minecraft.key.BannerPattern
import com.typewritermc.engine.minecraft.key.BannerPatternTag
import com.typewritermc.engine.minecraft.key.Biome
import com.typewritermc.engine.minecraft.key.BlockEntityType
import com.typewritermc.engine.minecraft.key.BlockTag
import com.typewritermc.engine.minecraft.key.BlockTransformer
import com.typewritermc.engine.minecraft.key.CatSoundVariant
import com.typewritermc.engine.minecraft.key.CatVariant
import com.typewritermc.engine.minecraft.key.ChickenSoundVariant
import com.typewritermc.engine.minecraft.key.ChickenVariant
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.CowSoundVariant
import com.typewritermc.engine.minecraft.key.CowVariant
import com.typewritermc.engine.minecraft.key.DamageType
import com.typewritermc.engine.minecraft.key.DamageTypeTag
import com.typewritermc.engine.minecraft.key.DecimalProvider
import com.typewritermc.engine.minecraft.key.DialogId
import com.typewritermc.engine.minecraft.key.Dimension
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.EnchantmentTag
import com.typewritermc.engine.minecraft.key.EntityType
import com.typewritermc.engine.minecraft.key.EntityTypeTag
import com.typewritermc.engine.minecraft.key.EquipmentModel
import com.typewritermc.engine.minecraft.key.Font
import com.typewritermc.engine.minecraft.key.FrogVariant
import com.typewritermc.engine.minecraft.key.GameRule
import com.typewritermc.engine.minecraft.key.Instrument
import com.typewritermc.engine.minecraft.key.ItemModel
import com.typewritermc.engine.minecraft.key.ItemTag
import com.typewritermc.engine.minecraft.key.JukeboxSong
import com.typewritermc.engine.minecraft.key.JukeboxSongTag
import com.typewritermc.engine.minecraft.key.KeyKind
import com.typewritermc.engine.minecraft.key.LootTable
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
import com.typewritermc.engine.minecraft.key.WaypointStyle
import com.typewritermc.engine.minecraft.key.WholeProvider
import com.typewritermc.engine.minecraft.key.WolfSoundVariant
import com.typewritermc.engine.minecraft.key.WolfVariant
import com.typewritermc.engine.minecraft.key.ZombieNautilusVariant
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.stored.Known
import com.typewritermc.stored.Reported

/** Every kind of key a [RegistryReport] tells about. */
object Registries {
    val all: List<Reported<*, RegistryReport, *>> =
        listOf(
            EntityType.listed(EntityType::key),
            ParticleType.listed(ParticleType::key),
            PotionEffectType.listed(PotionEffectType::key),
            Potion.listed(Potion::key),
            Enchantment.described(Enchantment::key, RegistryReport::enchantments) {
                if (it.minLevel == it.maxLevel) "only level ${it.maxLevel}" else "levels ${it.minLevel} to ${it.maxLevel}"
            },
            Attribute.listed(Attribute::key),
            DamageType.listed(DamageType::key),
            Biome.listed(Biome::key),
            Dimension.listed(Dimension::key),
            Structure.listed(Structure::key),
            Advancement.listed(Advancement::key),
            Recipe.listed(Recipe::key),
            LootTable.listed(LootTable::key),
            GameRule.described(GameRule::key, RegistryReport::gameRules) {
                when (it.valueType) {
                    GameRuleValue.TrueOrFalse -> "true or false"
                    GameRuleValue.WholeNumber -> "a whole number"
                    GameRuleValue.Other -> "another kind of value"
                }
            },
            Statistic.listed(Statistic::key),
            VillagerProfession.listed(VillagerProfession::key),
            VillagerType.listed(VillagerType::key),
            PaintingVariant.listed(PaintingVariant::key),
            TrimPattern.listed(TrimPattern::key),
            TrimMaterial.listed(TrimMaterial::key),
            BannerPattern.listed(BannerPattern::key),
            JukeboxSong.listed(JukeboxSong::key),
            Instrument.listed(Instrument::key),
            DialogId.listed(DialogId::key),
            ComponentType.listed(ComponentType::key),
            CatVariant.listed(CatVariant::key),
            ChickenVariant.listed(ChickenVariant::key),
            CowVariant.listed(CowVariant::key),
            FrogVariant.listed(FrogVariant::key),
            PigVariant.listed(PigVariant::key),
            WolfVariant.listed(WolfVariant::key),
            ZombieNautilusVariant.listed(ZombieNautilusVariant::key),
            CatSoundVariant.listed(CatSoundVariant::key),
            ChickenSoundVariant.listed(ChickenSoundVariant::key),
            CowSoundVariant.listed(CowSoundVariant::key),
            PigSoundVariant.listed(PigSoundVariant::key),
            WolfSoundVariant.listed(WolfSoundVariant::key),
            ItemTag.described(ItemTag::key, { it.itemTags.facts(::ItemTagFacts) }) { counted(it.items.size, "item") },
            BlockTag.described(BlockTag::key, { it.blockTags.facts(::BlockTagFacts) }) { counted(it.blocks.size, "block") },
            EntityTypeTag.described(EntityTypeTag::key, { it.entityTypeTags.facts(::EntityTypeTagFacts) }) {
                counted(it.entityTypes.size, "entity type")
            },
            SoundEvent.listed(SoundEvent::key),
            Font.listed(Font::key),
            ItemModel.listed(ItemModel::key),
            WaypointStyle.listed(WaypointStyle::key),
            AttributeTag.listed(AttributeTag::key),
            BannerPatternTag.listed(BannerPatternTag::key),
            BlockEntityType.listed(BlockEntityType::key),
            BlockTransformer.listed(BlockTransformer::key),
            DamageTypeTag.listed(DamageTypeTag::key),
            DecimalProvider.listed(DecimalProvider::key),
            EnchantmentTag.listed(EnchantmentTag::key),
            EquipmentModel.listed(EquipmentModel::key),
            JukeboxSongTag.listed(JukeboxSongTag::key),
            MapDecorationType.listed(MapDecorationType::key),
            PotionEffectTypeTag.listed(PotionEffectTypeTag::key),
            PotionTag.listed(PotionTag::key),
            PotteryPattern.listed(PotteryPattern::key),
            TrimMaterialTag.listed(TrimMaterialTag::key),
            TrimPatternTag.listed(TrimPatternTag::key),
            VillagerTypeTag.listed(VillagerTypeTag::key),
            WholeProvider.listed(WholeProvider::key),
        )
}

@TypewriterDynamicProvider
object RegistryReports : DynamicProvider {
    override fun Dynamics.register() {
        Registries.all.forEach { reported(it) }
    }
}

/** A kind of which a server only says which keys it has. */
private inline fun <reified K : Any> KeyKind<K>.listed(noinline named: (K) -> String): Reported<K, RegistryReport, Known> {
    val kind = this
    return described(named, { report -> report.keys[kind.label]?.associate { kind.of(it) to Known } }, describe = null)
}

/** A kind of which a server also says the [facts] of each key, written out by [describe]. */
private inline fun <reified K : Any, reified F : Any> KeyKind<K>.described(
    noinline named: (K) -> String,
    noinline facts: (RegistryReport) -> Map<K, F>?,
    noinline describe: ((F) -> String)?,
): Reported<K, RegistryReport, F> {
    val kind = this
    return Reported(
        key = K::class,
        report = RegistryReport::class,
        fact = F::class,
        label = label,
        named = named,
        facts = facts,
        open = open,
        written = { kind.of(it) },
        describe = describe,
    )
}

private fun <T : Any, M : Any, F> Map<T, TagContents<T, M>>?.facts(facts: (Set<M>) -> F): Map<T, F>? =
    this?.members()?.mapValues { (_, members) -> facts(members) }

private fun counted(
    amount: Int,
    one: String,
): String =
    when (amount) {
        0 -> "no ${one}s"
        1 -> "1 $one"
        else -> "$amount ${one}s"
    }

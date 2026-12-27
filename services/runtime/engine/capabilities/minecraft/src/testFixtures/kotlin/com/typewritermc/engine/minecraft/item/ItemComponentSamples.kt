package com.typewritermc.engine.minecraft.item

import com.typewritermc.engine.minecraft.key.Attribute
import com.typewritermc.engine.minecraft.key.AttributeTag
import com.typewritermc.engine.minecraft.key.BannerPattern
import com.typewritermc.engine.minecraft.key.BannerPatternTag
import com.typewritermc.engine.minecraft.key.BlockEntityType
import com.typewritermc.engine.minecraft.key.BlockTag
import com.typewritermc.engine.minecraft.key.BlockTransformer
import com.typewritermc.engine.minecraft.key.BlockType
import com.typewritermc.engine.minecraft.key.CatSoundVariant
import com.typewritermc.engine.minecraft.key.CatVariant
import com.typewritermc.engine.minecraft.key.ChickenSoundVariant
import com.typewritermc.engine.minecraft.key.ChickenVariant
import com.typewritermc.engine.minecraft.key.CowSoundVariant
import com.typewritermc.engine.minecraft.key.CowVariant
import com.typewritermc.engine.minecraft.key.DamageType
import com.typewritermc.engine.minecraft.key.DamageTypeTag
import com.typewritermc.engine.minecraft.key.DecimalProvider
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.EnchantmentTag
import com.typewritermc.engine.minecraft.key.EntityType
import com.typewritermc.engine.minecraft.key.EntityTypeTag
import com.typewritermc.engine.minecraft.key.EquipmentModel
import com.typewritermc.engine.minecraft.key.FrogVariant
import com.typewritermc.engine.minecraft.key.Instrument
import com.typewritermc.engine.minecraft.key.ItemModel
import com.typewritermc.engine.minecraft.key.ItemTag
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.key.JukeboxSong
import com.typewritermc.engine.minecraft.key.JukeboxSongTag
import com.typewritermc.engine.minecraft.key.LootTable
import com.typewritermc.engine.minecraft.key.MapDecorationType
import com.typewritermc.engine.minecraft.key.NamespacedKey
import com.typewritermc.engine.minecraft.key.PaintingVariant
import com.typewritermc.engine.minecraft.key.PigSoundVariant
import com.typewritermc.engine.minecraft.key.PigVariant
import com.typewritermc.engine.minecraft.key.Potion
import com.typewritermc.engine.minecraft.key.PotionEffectType
import com.typewritermc.engine.minecraft.key.PotionEffectTypeTag
import com.typewritermc.engine.minecraft.key.PotionTag
import com.typewritermc.engine.minecraft.key.PotteryPattern
import com.typewritermc.engine.minecraft.key.Recipe
import com.typewritermc.engine.minecraft.key.SoundEvent
import com.typewritermc.engine.minecraft.key.TrimMaterial
import com.typewritermc.engine.minecraft.key.TrimMaterialTag
import com.typewritermc.engine.minecraft.key.TrimPattern
import com.typewritermc.engine.minecraft.key.TrimPatternTag
import com.typewritermc.engine.minecraft.key.VillagerType
import com.typewritermc.engine.minecraft.key.VillagerTypeTag
import com.typewritermc.engine.minecraft.key.WholeProvider
import com.typewritermc.engine.minecraft.key.WolfSoundVariant
import com.typewritermc.engine.minecraft.key.WolfVariant
import com.typewritermc.engine.minecraft.key.ZombieNautilusVariant
import com.typewritermc.engine.minecraft.space.BlockLocation
import com.typewritermc.engine.minecraft.space.World
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.types.Color
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/**
 * Item components with every part set to something else than its default, so losing any part changes the value. [item] is
 * a plain item for those that hold one, and [release] is where their saved entities come from.
 */
class ItemComponentSamples(
    private val item: Item,
    private val release: GameVersion,
) {
    private val red = Color.parseRgb("#CC3311")
    private val blue = Color.parseRgb("#3366CC")
    private val snap = ItemSound.Named(SoundEvent.of("entity.item.break"))
    private val horn = ItemSound.Own(file = NamespacedKey("ferry:horn"), range = 32f)
    private val data = Nbt.Compound(mapOf("ferry" to Nbt.Compound(mapOf("line" to Nbt.IntValue(7), "name" to Nbt.Text("it's \"late\"\n")))))
    private val speed =
        StatusEffect(
            effect = PotionEffectType.of("speed"),
            amplifier = 200,
            duration = null,
            ambient = true,
            showParticles = false,
            showIcon = true,
            hidden = StatusEffect(PotionEffectType.of("speed"), duration = 30.seconds),
        )
    private val burst = FireworkBurst(FireworkShape.Star, listOf(red, blue), listOf(blue), hasTrail = true, hasTwinkle = true)
    private val few = WholeRange(min = 1, max = 3)

    /** One of each component, all in the form the newest release has. */
    val each: List<ItemComponent> = stacking() + looks() + fighting() + using() + contents() + blocks() + mobs()

    /** Every other form a part of them can have, also those only older releases have. */
    val otherForms: List<ItemComponent> = otherChoices() + tests()

    private fun stacking() =
        listOf(
            MaxStackSize(16),
            MaxDamage(250),
            DamageTaken(12),
            Unbreakable,
            RepairCost(7),
            Enchantable(15),
            Enchantments(mapOf(Enchantment.of("sharpness") to 255, Enchantment.of("mypack:swift") to 1)),
            StoredEnchantments(mapOf(Enchantment.of("mending") to 1)),
            Repairable(ItemTypeGroup.Tagged(ItemTag.of("planks"))),
            DamageResistant(DamageTypeGroup.Tagged(DamageTypeTag.of("is_fire"))),
            IntangibleProjectile,
            CustomData(data),
        )

    private fun looks() =
        listOf(
            CustomName(RichText("<red>Ferry ticket")),
            ItemName(RichText("<bold>Ticket")),
            Lore(listOf(RichText("<gray>One crossing"), RichText(""), RichText("<gray>One crossing"))),
            Rarity(RarityTier.Epic),
            EnchantmentGlint(false),
            ShownModel(ItemModel.of("mypack:ticket")),
            TooltipStyle(NamespacedKey.of("mypack:parchment")),
            TooltipDisplay(hideTooltip = true, hidden = setOf(Enchantments.type)),
            CustomModelData(listOf(1.5f, 1.5f), listOf(true, false), listOf("a", "a"), listOf(blue)),
            DyedColor(blue),
            ArmorTrim(TrimMaterialChoice.Named(TrimMaterial.of("gold")), TrimPatternChoice.Named(TrimPattern.of("coast"))),
            Dye(DyeColor.LightBlue),
            MapColor(red),
            BannerLayers(listOf(BannerLayer(DyeColor.Red, BannerPatternChoice.Named(BannerPattern.of("creeper"))))),
            ShieldColor(DyeColor.Lime),
            FireworkStar(burst),
            Fireworks(listOf(burst), flightDuration = 200),
            HeadProfile(
                name = "Ferryman",
                account = AccountId("069a79f4-44e9-4726-a5be-fca90e38aaf5"),
                properties = listOf(ProfileProperty("textures", "c2tpbg==", "signed"), ProfileProperty("other", "value")),
                texture = NamespacedKey("ferry:skin"),
                cape = NamespacedKey("ferry:cape"),
                elytra = NamespacedKey("ferry:elytra"),
                model = SkinModel.Slim,
            ),
        )

    private fun fighting() =
        listOf(
            Weapon(itemDamagePerAttack = 2, disableBlockingFor = 5.seconds),
            MinimumAttackCharge(0.5f),
            AttackDamageType(DamageType.of("mace_smash")),
            AttackRange(0.5f, 4f, 1f, 6f, 0.25f, 0.5f),
            AttributeModifiers(
                listOf(
                    AttributeModifier(
                        attribute = Attribute.of("attack_damage"),
                        id = NamespacedKey("ferry:oar"),
                        amount = 0.1,
                        operation = AttributeOperation.AddMultipliedBase,
                        slot = EquipmentSlotGroup.MainHand,
                        display = AttributeDisplay.Override(RichText("<red>Heavy")),
                    ),
                ),
            ),
            BlocksAttacks(
                delay = 250.milliseconds,
                disableCooldownScale = 0.5f,
                reductions = listOf(DamageReduction(DamageTypeGroup.Listed(listOf(DamageType.of("arrow"))), 1f, 0.5f, 45f)),
                wear = BlockingWear(threshold = 2f, base = 1f, factor = 0.5f),
                blockSound = snap,
                disabledSound = horn,
                bypassedBy = DamageTypeGroup.Tagged(DamageTypeTag.of("bypasses_shield")),
            ),
            PiercingWeapon(dealsKnockback = false, dismounts = true, sound = snap, hitSound = horn),
            KineticWeapon(
                contactCooldown = 1.seconds,
                delay = 50.milliseconds,
                dismount = WeaponCondition(2.seconds, 1f, 0.5f),
                knockback = WeaponCondition(3.seconds, 2f, 1.5f),
                damage = WeaponCondition(4.seconds, 3f, 2.5f),
                forwardMovement = 0.4f,
                damageMultiplier = 1.5f,
                sound = snap,
                hitSound = horn,
            ),
            SwingAnimation(SwingKind.Stab, 500.milliseconds),
            AttackAnimation(SwingKind.Stab, 500.milliseconds),
            InteractAnimation(SwingKind.None, 250.milliseconds),
            DeathProtection(listOf(ConsumeEffect.ClearAllEffects, ConsumeEffect.ApplyEffects(listOf(speed), probability = 0.5f))),
        )

    private fun using() =
        listOf(
            Food(nutrition = 4, saturation = 2.4f, canAlwaysEat = true),
            UseCooldown(1500.milliseconds, NamespacedKey.of("mypack:wands")),
            UseRemainder(item),
            UseEffects(canSprint = true, speedMultiplier = 0.75f, interactVibrations = false),
            Consumable(
                time = 2.5.seconds,
                animation = UseAnimation.TootHorn,
                sound = horn,
                hasParticles = false,
                effects =
                    listOf(
                        ConsumeEffect.RemoveEffects(PotionEffectTypeGroup.Listed(listOf(PotionEffectType.of("poison")))),
                        ConsumeEffect.TeleportRandomly(diameter = 8f, directionalParticles = false),
                        ConsumeEffect.PlaySound(snap),
                    ),
            ),
            Equippable(
                slot = EquipmentSlot.Head,
                equipSound = snap,
                model = EquipmentModel("ferry:captain"),
                cameraOverlay = NamespacedKey("ferry:fog"),
                allowedEntities = EntityTypeGroup.Tagged(EntityTypeTag.of("skeletons")),
                dispensable = false,
                swappable = false,
                damageOnHurt = false,
                equipOnInteract = true,
                canBeSheared = true,
                shearingSound = horn,
            ),
            Glider,
            Tool(
                rules =
                    listOf(
                        ToolRule(BlockGroup.Tagged(BlockTag.of("logs")), speed = 4f, correctForDrops = true),
                        ToolRule(BlockGroup.Listed(listOf(BlockType.of("cobweb"), BlockType.of("vine")))),
                    ),
                defaultMiningSpeed = 2f,
                damagePerBlock = 0,
                canDestroyBlocksInCreative = false,
            ),
            BreakSound(snap),
            NoteBlockSound(SoundEvent.of("entity.cat.purr")),
            JukeboxPlayable(JukeboxSong.of("cat")),
            PlayedInstrument(InstrumentChoice.Named(Instrument.of("ponder_goat_horn"))),
            PotionDurationScale(0.25f),
            OminousBottleAmplifier(4),
            BlockTransforming(BlockTransformer.of("axe")),
            Compostable(WholeAmount.Fixed(2)),
            CookingFuel(WholeAmount.Fixed(1600), DecimalAmount.Fixed(1.5f)),
            BrewingFuel(
                uses = WholeAmount.Provided(WholeProvider.of("brewing/uses_default")),
                speedMultiplier = DecimalAmount.Provided(DecimalProvider.of("speed")),
            ),
            VillagerFood(3),
            MobVisibility(EntityTypeGroup.Listed(listOf(EntityType.of("creeper"))), visibility = 0.5f),
        )

    private fun contents() =
        listOf(
            Container(mapOf(0 to item, 255 to item)),
            BundleContents(listOf(item, item)),
            ChargedProjectiles(listOf(item)),
            SulfurCubeContent(item),
            MapId(31),
            MapMarks(mapOf("dock" to MapMark(MapDecorationType.of("red_x"), 10.5, -3.25, 90f))),
            PotionContents(Potion.of("swiftness"), red, listOf(speed), "ferry"),
            StewEffects(listOf(StewEffect(PotionEffectType.of("night_vision"), 5.seconds))),
            BookContent(listOf(BookPage("Day one", filtered = "Day ***"), BookPage("Day two"))),
            WrittenBookContent(
                title = BookTitle("The crossing", filtered = "The ***"),
                author = "Ferryman",
                generation = BookGeneration.CopyOfCopy,
                pages = listOf(WrittenPage(RichText("<red>Land"), filtered = RichText("***")), WrittenPage(RichText("Sea"))),
                resolved = true,
            ),
            KnowledgeRecipes(listOf(Recipe.of("oak_boat"))),
            LodestoneTracker(BlockLocation(World.of("overworld"), -1, 64, 30_000_000), tracked = false),
            ProvidesTrimMaterial(TrimMaterialChoice.Named(TrimMaterial.of("gold"))),
            ProvidesBannerPatterns(BannerPatternGroup.Tagged(BannerPatternTag.of("pattern_item/creeper"))),
            ProvidesPotteryPattern(PotteryPattern.of("heart")),
        )

    private fun blocks() =
        listOf(
            CanPlaceOn(listOf(BlockPredicate(blocks = BlockGroup.Listed(listOf(BlockType.of("oak_log")))))),
            CanBreak(
                listOf(
                    BlockPredicate(
                        blocks = BlockGroup.Tagged(BlockTag.of("beehives")),
                        state = mapOf("facing" to StateTest.Exactly("north"), "honey_level" to StateTest.Between("1", "5")),
                        data = data,
                    ),
                    BlockPredicate(),
                ),
            ),
            DebugStickState(mapOf(BlockType.of("oak_log") to "axis")),
            PlacedBlockState(mapOf("axis" to "x")),
            PlacedBlockData(SavedBlockEntity(BlockEntityType.of("chest"), data, release)),
            PotDecorations(back = item, left = null, right = item, front = null),
            Bees(listOf(Bee(SavedEntity(EntityType.of("bee"), data, release), shortestStay = 30.seconds, stayed = 1.seconds))),
            Lock(ItemPredicate(items = ItemTypeGroup.Listed(listOf(ItemType.of("tripwire_hook"))), count = few)),
            ContainerLoot(LootTable.of("chests/simple_dungeon"), seed = Long.MIN_VALUE),
            SignFront(sides("<red>Harbour"), sides("***"), DyeColor.White, glowing = true),
            SignBack(sides("Back"), null, DyeColor.Blue, glowing = true),
            Waxed,
        )

    private fun sides(first: String) = listOf(RichText(first), RichText(""), RichText(""), RichText("<bold>1"))

    private fun mobs() =
        listOf(
            SpawnedEntity(SavedEntity(EntityType.of("armor_stand"), data, release)),
            BucketedEntity(SavedData(data, release)),
            VillagerLook(VillagerType.of("snow")),
            WolfLook(WolfVariant.of("ashen")),
            WolfVoice(WolfSoundVariant.of("big")),
            WolfCollar(DyeColor.Pink),
            FoxLook(FoxVariant.Snow),
            SalmonSize(SalmonLength.Large),
            ParrotLook(ParrotVariant.YellowBlue),
            TropicalFishLook(TropicalFishPattern.Clayfish),
            TropicalFishColor(DyeColor.Cyan),
            TropicalFishPatternColor(DyeColor.Green),
            MooshroomLook(MooshroomVariant.Brown),
            RabbitLook(RabbitVariant.WhiteSplotched),
            PigLook(PigVariant.of("cold")),
            PigVoice(PigSoundVariant.of("big")),
            CowLook(CowVariant.of("warm")),
            CowVoice(CowSoundVariant.of("moody")),
            ChickenLook(ChickenVariant.of("cold")),
            ChickenVoice(ChickenSoundVariant.of("picky")),
            ZombieNautilusLook(ZombieNautilusVariant.of("warm")),
            FrogLook(FrogVariant.of("warm")),
            HorseLook(HorseColor.DarkBrown),
            PaintingLook(PaintingChoice.Named(PaintingVariant.of("kebab"))),
            LlamaLook(LlamaVariant.Gray),
            AxolotlLook(AxolotlVariant.Blue),
            CatLook(CatVariant.of("siamese")),
            CatVoice(CatSoundVariant.of("royal")),
            CatCollar(DyeColor.Orange),
            SheepColor(DyeColor.Magenta),
            ShulkerColor(DyeColor.Purple),
            CushionColor(DyeColor.Gray),
        )

    private fun otherChoices() =
        listOf(
            ArmorTrim(ownMaterial(palette = NamespacedKey("ferry:brass")), ownPattern(template = null)),
            ArmorTrim(ownMaterial(assetName = "brass", assets = true), ownPattern(template = null)),
            ArmorTrim(ownMaterial(assetName = "brass", ingredient = ItemType.of("copper_ingot")), ownPattern(ItemType.of("paper"))),
            BannerLayers(listOf(BannerLayer(DyeColor.Black, BannerPatternChoice.Own(NamespacedKey("ferry:anchor"), "block.ferry.anchor")))),
            PlayedInstrument(InstrumentChoice.Own(horn, 64f, 2.5.seconds, durabilityDamage = 1, description = RichText("<gold>Fog horn"))),
            PlayedInstrument(InstrumentChoice.Own(snap, 64f, 2.5.seconds, description = RichText("Fog horn"))),
            PaintingLook(PaintingChoice.Own(NamespacedKey("ferry:map"), 2, 3, RichText("Map"), RichText("<gray>Ferryman"))),
            Consumable(animation = UseAnimation.Trident),
            Consumable(animation = UseAnimation.Spear),
            AttributeModifiers(listOf(modifier(AttributeDisplay.Default), modifier(AttributeDisplay.Hidden))),
            Repairable(ItemTypeGroup.Listed(listOf(ItemType.of("oak_planks")))),
            DamageResistant(DamageTypeGroup.Listed(listOf(DamageType.of("lava")))),
            ProvidesBannerPatterns(BannerPatternGroup.Listed(listOf(BannerPattern.of("creeper")))),
            DeathProtection(listOf(ConsumeEffect.RemoveEffects(PotionEffectTypeGroup.Tagged(PotionEffectTypeTag.of("mypack:harmful"))))),
            PotionContents(),
        )

    private fun modifier(display: AttributeDisplay) =
        AttributeModifier(Attribute.of("luck"), NamespacedKey("ferry:luck"), 1.0, AttributeOperation.AddValue, display = display)

    private fun ownMaterial(
        assetName: String? = null,
        palette: NamespacedKey? = null,
        ingredient: ItemType? = null,
        assets: Boolean = false,
    ) = TrimMaterialChoice.Own(
        assetName = assetName,
        palette = palette,
        description = RichText("<gold>Brass"),
        ingredient = ingredient,
        armorAssets = if (assets) mapOf(EquipmentModel.of("gold") to "brass_darker") else emptyMap(),
    )

    private fun ownPattern(template: ItemType?) =
        TrimPatternChoice.Own(asset = NamespacedKey("ferry:waves"), description = RichText("Waves"), template = template, decal = true)

    private fun tests(): List<ItemComponent> =
        listOf(
            setOf(ComponentTest.DamageTest(taken = few, left = WholeRange(min = 5))),
            setOf(ComponentTest.EnchantmentsTest(listOf(enchantments(EnchantmentGroup.Tagged(EnchantmentTag.of("curse")))))),
            setOf(ComponentTest.StoredEnchantmentsTest(listOf(enchantments(EnchantmentGroup.Listed(listOf(Enchantment.of("mending"))))))),
            setOf(ComponentTest.PotionTest(potions = PotionGroup.Listed(listOf(Potion.of("swiftness"))))),
            setOf(ComponentTest.PotionTest(PotionGroup.Tagged(PotionTag.of("tradeable")), effectsTest())),
            setOf(ComponentTest.CustomDataTest(data)),
            setOf(ComponentTest.ContainerTest(ItemsPredicate(contains = listOf(ItemPredicate(count = few)), size = few))),
            setOf(ComponentTest.BundleTest(ItemsPredicate(count = listOf(ItemsPredicateCount(ItemPredicate(), few))))),
            setOf(ComponentTest.FireworkStarTest(FireworkBurstPredicate(FireworkShape.Creeper, hasTwinkle = true, hasTrail = false))),
            setOf(ComponentTest.FireworksTest(fireworksTest(), flightDuration = few)),
            setOf(ComponentTest.BookTest(PagesPredicate(listOf("Day one"), listOf(PagesPredicateCount("Day two", few)), few))),
            setOf(ComponentTest.WrittenBookTest(writtenPages(), "Ferryman", "The crossing", generation = few, resolved = true)),
            setOf(ComponentTest.AttributeModifiersTest(modifiersTest())),
            setOf(ComponentTest.TrimTest(anyTrim(), TrimPatternGroup.Listed(listOf(TrimPattern.of("coast"))))),
            setOf(ComponentTest.TrimTest(null, TrimPatternGroup.Tagged(TrimPatternTag.of("mypack:rare")))),
            setOf(ComponentTest.TrimTest(TrimMaterialGroup.Listed(listOf(TrimMaterial.of("gold"))))),
            setOf(ComponentTest.JukeboxTest(JukeboxSongGroup.Tagged(JukeboxSongTag.of("mypack:calm")))),
            setOf(ComponentTest.JukeboxTest(JukeboxSongGroup.Listed(listOf(JukeboxSong.of("cat"))))),
            setOf(ComponentTest.VillagerTest(VillagerTypeGroup.Listed(listOf(VillagerType.of("snow"))))),
            setOf(ComponentTest.VillagerTest(VillagerTypeGroup.Tagged(VillagerTypeTag.of("mypack:cold")))),
            setOf(ComponentTest.Present(Food.type), ComponentTest.DamageTest(taken = few)),
        ).map { Lock(ItemPredicate(tests = it)) } +
            Lock(ItemPredicate(components = setOf(Unbreakable, StewEffects(emptyList()), UseRemainder(item)))) +
            CanBreak(listOf(BlockPredicate(components = setOf(CustomName(RichText("Dock"))), tests = setOf(ComponentTest.DamageTest(few)))))

    private fun enchantments(group: EnchantmentGroup) = EnchantmentPredicate(group, few)

    private fun effectsTest(): EffectsPredicate {
        val lasting = StatusEffectPredicate(amplifier = few, duration = WholeRange(max = 200), ambient = true, visible = false)
        val speed = mapOf(PotionEffectType.of("speed") to lasting)
        return EffectsPredicate(listOf(speed), listOf(EffectsPredicateCount(speed, few)), few)
    }

    private fun fireworksTest(): FireworkBurstsPredicate {
        val star = FireworkBurstPredicate(FireworkShape.Star)
        return FireworkBurstsPredicate(listOf(star), listOf(FireworkBurstsPredicateCount(star, few)), few)
    }

    private fun writtenPages() =
        WrittenPagesPredicate(listOf(RichText("<red>Land")), listOf(WrittenPagesPredicateCount(RichText("Sea"), few)), few)

    private fun modifiersTest(): AttributeModifiersPredicate {
        val byKey =
            AttributeModifierPredicate(
                attributes = AttributeGroup.Listed(listOf(Attribute.of("luck"))),
                id = NamespacedKey("ferry:luck"),
                amount = DecimalRange(0.5, 1.5),
                operation = AttributeOperation.AddMultipliedTotal,
                slot = EquipmentSlotGroup.Armor,
            )
        val byTag = AttributeModifierPredicate(AttributeGroup.Tagged(AttributeTag.of("mypack:defence")))
        return AttributeModifiersPredicate(listOf(byKey), listOf(AttributeModifiersPredicateCount(byTag, few)), few)
    }

    private fun anyTrim() = TrimMaterialGroup.Tagged(TrimMaterialTag.of("mypack:metals"))
}

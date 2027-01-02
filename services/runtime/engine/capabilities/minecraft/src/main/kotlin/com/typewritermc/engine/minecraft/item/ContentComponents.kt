package com.typewritermc.engine.minecraft.item

import com.typewritermc.engine.minecraft.key.JukeboxSong
import com.typewritermc.engine.minecraft.key.SoundEvent
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

// What an item carries: other items, plugin data, a map, a song.

/** The items in a chest, a shulker box or another container, each by its slot. A slot left out is empty. */
@TypewriterType(id = CONTAINER_TYPE_ID)
@TypewriterDisplay(
    description = "Choose what goes in each slot of a chest or shulker box. Slots you leave out stay empty.",
    icon = "mdi:treasure-chest-outline",
)
data class Container(
    val slots: Map<Int, Item>,
) : ItemComponent {
    init {
        slots.keys.forEach { require(it in 0..255) { "A container has slots 0 to 255, not $it." } }
    }

    override fun address() = Companion

    override fun mapHeld(change: (place: String, item: Item) -> Item): Container =
        copy(slots = slots.mapValues { (slot, item) -> change(slot.toString(), item) })

    companion object : ComponentAddress<Container>("container", Container::class.java)
}

/** The items in a bundle, the one on top first. */
@TypewriterType(id = BUNDLE_CONTENTS_TYPE_ID)
@TypewriterDisplay(description = "The first item sits on top of the bundle.", icon = "mdi:sack")
data class BundleContents(
    val items: List<Item>,
) : ItemComponent {
    override fun address() = Companion

    override fun mapHeld(change: (place: String, item: Item) -> Item): BundleContents =
        copy(items = items.mapIndexed { place, item -> change(place.toString(), item) })

    companion object : ComponentAddress<BundleContents>("bundle_contents", BundleContents::class.java)
}

/** What a crossbow is loaded with. */
@TypewriterType(id = CHARGED_PROJECTILES_TYPE_ID)
@TypewriterDisplay(description = "What a crossbow is loaded with.", icon = "mdi:bow-arrow")
data class ChargedProjectiles(
    val projectiles: List<Item>,
) : ItemComponent {
    override fun address() = Companion

    override fun mapHeld(change: (place: String, item: Item) -> Item): ChargedProjectiles =
        copy(projectiles = projectiles.mapIndexed { place, item -> change(place.toString(), item) })

    companion object : ComponentAddress<ChargedProjectiles>("charged_projectiles", ChargedProjectiles::class.java)
}

/** What is left in the hand when the item is used up, such as the bowl of a stew. */
@TypewriterType(id = USE_REMAINDER_TYPE_ID)
@TypewriterDisplay(
    description = "Choose what the player keeps after use, like the bowl after eating stew.",
    icon = "mdi:bowl-outline",
)
data class UseRemainder(
    val item: Item,
) : ItemComponent {
    override fun address() = Companion

    override fun mapHeld(change: (place: String, item: Item) -> Item): UseRemainder = copy(item = change("item", item))

    companion object : ComponentAddress<UseRemainder>("use_remainder", UseRemainder::class.java)
}

/** Everything plugins and datapacks keep on the item, whole, so copying another plugin's item loses nothing. */
@TypewriterType(id = CUSTOM_DATA_TYPE_ID)
@TypewriterDisplay(description = "Stores extra details about this item for plugins and data packs.", icon = "mdi:code-braces")
data class CustomData(
    val tags: Nbt.Compound,
) : ItemComponent {
    init {
        tags.requireKeepable()
    }

    override fun address() = Companion

    override fun limits(
        version: GameVersion,
        beside: ItemComponents,
    ): List<String> = tags.limits(version)

    companion object : ComponentAddress<CustomData>("custom_data", CustomData::class.java)
}

/** Which map a filled map shows. */
@TypewriterType(id = MAP_ID_TYPE_ID)
@TypewriterDisplay(description = "Choose which map to show by its number.", icon = "mdi:map-outline")
data class MapId(
    val number: Int,
) : ItemComponent {
    override fun address() = Companion

    companion object : ComponentAddress<MapId>("map_id", MapId::class.java)
}

/** The song a jukebox plays for the item. */
@TypewriterType(id = JUKEBOX_PLAYABLE_TYPE_ID)
@TypewriterDisplay(description = "Choose the song that plays when a player puts this item in a jukebox.", icon = "mdi:music-circle-outline")
data class JukeboxPlayable(
    val song: JukeboxSong,
) : ItemComponent {
    override fun address() = Companion

    companion object : ComponentAddress<JukeboxPlayable>("jukebox_playable", JukeboxPlayable::class.java)
}

/** The sound a note block makes with this head on top. */
@TypewriterType(id = NOTE_BLOCK_SOUND_TYPE_ID)
@TypewriterDisplay(description = "Place this head on a note block to make it play this sound.", icon = "mdi:music-note")
data class NoteBlockSound(
    val sound: SoundEvent,
) : ItemComponent {
    override fun address() = Companion

    companion object : ComponentAddress<NoteBlockSound>("note_block_sound", NoteBlockSound::class.java)
}

/** How much longer or shorter the effects of a potion last. */
@TypewriterType(id = POTION_DURATION_SCALE_TYPE_ID)
@TypewriterDisplay(description = "Use 2 to make potion effects last twice as long, or 0.5 for half as long.", icon = "mdi:timer-outline")
data class PotionDurationScale(
    val scale: Float,
) : ItemComponent {
    init {
        require(scale.isFinite() && scale >= 0) { "A potion cannot last $scale times as long." }
    }

    override fun address() = Companion

    companion object :
        ComponentAddress<PotionDurationScale>(
            "potion_duration_scale",
            PotionDurationScale::class.java,
            Availability(since = GameVersion(1, 21, 5)),
        )
}

/** How strong the bad omen of an ominous bottle is, from 0 to 4. */
@TypewriterType(id = OMINOUS_BOTTLE_AMPLIFIER_TYPE_ID)
@TypewriterDisplay(description = "Choose the strength of Bad Omen, from 0 to 4.", icon = "mdi:bottle-tonic-skull-outline")
data class OminousBottleAmplifier(
    val amplifier: Int,
) : ItemComponent {
    init {
        require(amplifier in 0..4) { "An ominous bottle has strength 0 to 4, not $amplifier." }
    }

    override fun address() = Companion

    companion object : ComponentAddress<OminousBottleAmplifier>("ominous_bottle_amplifier", OminousBottleAmplifier::class.java)
}

const val CONTAINER_TYPE_ID = "01a2ad93a9637c4497d97094ff82753d"
const val BUNDLE_CONTENTS_TYPE_ID = "01a2ad93a963791c8a5012ef7f2ab788"
const val CHARGED_PROJECTILES_TYPE_ID = "01a2ad93a963795bba33d92f91588497"
const val USE_REMAINDER_TYPE_ID = "01a2ad93a96371028ec3b4b9051a73b4"
const val CUSTOM_DATA_TYPE_ID = "01a2ad93a963718baeefaa460d1c7f31"
const val MAP_ID_TYPE_ID = "01a2ad93a96373d1b32da78c884e8dda"
const val JUKEBOX_PLAYABLE_TYPE_ID = "01a2ad93a963777ba7ff15c8de998d2f"
const val NOTE_BLOCK_SOUND_TYPE_ID = "01a2ad93a9637d4b988602e97541f8a3"
const val POTION_DURATION_SCALE_TYPE_ID = "01a2ad93a9637d71a56d397258e11e73"
const val OMINOUS_BOTTLE_AMPLIFIER_TYPE_ID = "01a2ad93a9637e81b7e32c3a57126a97"

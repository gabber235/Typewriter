package com.typewritermc.engine.minecraft.item

// What only some releases can keep, and the items inside a component. The generated components use these too.

/** A reason when [isSet] a part that [version] does not have. */
internal fun only(
    what: String,
    isSet: Boolean,
    version: GameVersion,
    since: GameVersion? = null,
    before: GameVersion? = null,
): List<String> =
    when {
        !isSet -> emptyList()
        since != null && version < since -> listOf("The $what needs Minecraft $since or newer.")
        before != null && version >= before -> listOf("Minecraft $before no longer has the $what.")
        else -> emptyList()
    }

/** A reason when a part [version] cannot do without is not set. */
internal fun needed(
    what: String,
    isSet: Boolean,
    version: GameVersion,
    since: GameVersion? = null,
    before: GameVersion? = null,
): List<String> {
    val isAsked = (since == null || version >= since) && (before == null || version < before)
    return if (isAsked && !isSet) listOf("Minecraft $version needs the $what.") else emptyList()
}

/** A reason when a group lists its members for a release from before [since], which could only name a tag. */
internal fun tagOnly(
    what: String,
    isListed: Boolean,
    version: GameVersion,
    since: GameVersion,
): List<String> = if (isListed && version < since) listOf("Before Minecraft $since the $what can only be a tag.") else emptyList()

/** Why a server on [version] could not keep these components together, each reason with its component. */
internal fun Set<ItemComponent>.componentLimits(version: GameVersion): List<String> =
    flatMap { component ->
        val address = component.address()
        val reasons =
            if (version in address.availability) {
                component.limits(version, ItemComponents.Exact(this))
            } else {
                listOf(address.availability.refusal(version))
            }
        reasons.map { "`${address.type.key}`: $it" }
    }

internal fun Nbt.Compound.limits(version: GameVersion): List<String> {
    if (version >= MIXED_LISTS) return emptyList()
    val mixed = levels().flatten().any { tag -> tag is Nbt.Items && tag.values.distinctBy { it::class }.size > 1 }
    return if (mixed) listOf("Before Minecraft $MIXED_LISTS a list holds tags of one kind.") else emptyList()
}

/** The release whose data format lets one list hold different tags. */
private val MIXED_LISTS = GameVersion(1, 21, 5)

/** This [change] for the items inside the part at [place], which it gets the whole place of. */
internal fun inside(
    place: String,
    change: (String, Item) -> Item,
): (String, Item) -> Item = { inner, item -> change("$place.$inner", item) }

internal fun Set<ItemComponent>.mapHeldAt(
    place: String,
    change: (String, Item) -> Item,
): Set<ItemComponent> = mapTo(LinkedHashSet()) { it.mapHeld(inside("$place.${it.address().type.key}", change)) }

internal fun Set<ComponentTest>.mapTestsHeldAt(
    place: String,
    change: (String, Item) -> Item,
): Set<ComponentTest> = mapTo(LinkedHashSet()) { it.mapHeld(inside("$place.${it::class.simpleName}", change)) }

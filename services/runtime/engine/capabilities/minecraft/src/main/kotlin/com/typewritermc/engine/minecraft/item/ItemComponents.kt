package com.typewritermc.engine.minecraft.item

import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.expression.literal
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterType

/**
 * What an item says about its own components. It never holds the defaults a server gives the item's type, so a
 * component missing here can still be on the item in the game: only a server can tell.
 */
@TypewriterType(id = ITEM_COMPONENTS_TYPE_ID)
sealed interface ItemComponents {
    /** The components the item sets itself. */
    fun own(): Set<ItemComponent>

    /** These with [component] set, in place of any other of its kind. */
    fun setting(component: ItemComponent): ItemComponents

    /** These without the component [type], also when the item's type has it by default. */
    fun removing(type: ComponentType): ItemComponents

    /** The same outcome as a change to an item type whose defaults are [prototype], as a server applies it. */
    fun over(prototype: Set<ComponentType>): Inherited

    /** The component at [address] when the item sets it itself. */
    operator fun <C : ItemComponent> get(address: ComponentAddress<C>): C? = own().firstNotNullOfOrNull(address::read)

    /** Starts from the defaults of the server the item is made on, then sets [overrides] and takes away [removed]. */
    @TypewriterDisplay(
        name = "On top of its type",
        description = "Start with the item's usual features. Choose which ones to add, change or remove.",
        icon = "mdi:layers-plus",
    )
    data class Inherited(
        val overrides: Set<ItemComponent> = emptySet(),
        val removed: Set<ComponentType> = emptySet(),
    ) : ItemComponents {
        init {
            overrides.requireOneOfEachKind()
            val both = overrides.types() intersect removed
            require(both.isEmpty()) { "An item cannot both set and remove these components: ${both.written()}." }
        }

        override fun own(): Set<ItemComponent> = overrides

        override fun setting(component: ItemComponent): Inherited =
            Inherited(overrides.replacing(component), removed - component.address().type)

        override fun removing(type: ComponentType): Inherited = Inherited(overrides.without(type), removed + type)

        override fun over(prototype: Set<ComponentType>): Inherited = this
    }

    /** Exactly [components] on every server, whatever defaults it has or gets later. */
    @TypewriterDisplay(
        name = "Only these",
        description = "The item keeps only the features you list here. An empty list removes them all.",
        icon = "mdi:format-list-checks",
    )
    data class Exact(
        val components: Set<ItemComponent> = emptySet(),
    ) : ItemComponents {
        init {
            components.requireOneOfEachKind()
        }

        override fun own(): Set<ItemComponent> = components

        override fun setting(component: ItemComponent): Exact = Exact(components.replacing(component))

        override fun removing(type: ComponentType): Exact = Exact(components.without(type))

        override fun over(prototype: Set<ComponentType>): Inherited = Inherited(components, prototype - components.types())
    }
}

/** Says what each part of a change to an item does, since its fields are named for the runtime. */
object ItemComponentsAuthoring : Authoring {
    val inheritedView =
        ItemComponentsInheritedDefinition.presentation {
            overrides {
                label("Added or changed")
                description(literal("Add a new feature or replace one of the item's usual features."))
            }
            removed {
                label("Taken away")
                description(literal("Choose which of the item's usual features to remove."))
            }
            remainingFields()
        }
}

/**
 * One component of an item, as a complete record of its own. An extension adds a component the game or a plugin has by
 * implementing this.
 */
@TypewriterRecordContract
interface ItemComponent {
    /** Which component this is. An item has at most one for each. */
    fun address(): ComponentAddress<*>

    /**
     * This component with [change] applied to every item inside it. [change] gets the place of each item too, which no
     * other item in here has. A component that holds items implements this, or nothing finds them.
     */
    fun mapHeld(change: (place: String, item: Item) -> Item): ItemComponent = this

    /** Why a server on [version], which has this component, could still not keep this value on an item with [beside]. */
    fun limits(
        version: GameVersion,
        beside: ItemComponents,
    ): List<String> = emptyList()
}

/** The items inside this component, by the place each one is in. */
fun ItemComponent.held(): Map<String, Item> {
    val found = LinkedHashMap<String, Item>()
    mapHeld { place, item -> item.also { found[place] = it } }
    return found
}

/** Where a component of the record type [C] sits on an item, so reading it gives that record: `components[Food]`. */
open class ComponentAddress<C : ItemComponent>(
    name: String,
    private val record: Class<C>,
    val availability: Availability = Availability(OLDEST),
) {
    val type: ComponentType = ComponentType.of(name)

    internal fun read(component: ItemComponent): C? = if (record.isInstance(component)) record.cast(component) else null
}

private fun Set<ItemComponent>.types(): Set<ComponentType> = mapTo(LinkedHashSet()) { it.address().type }

private fun Set<ItemComponent>.without(type: ComponentType): Set<ItemComponent> = filterTo(LinkedHashSet()) { it.address().type != type }

private fun Set<ItemComponent>.replacing(component: ItemComponent): Set<ItemComponent> = without(component.address().type) + component

internal fun Set<ItemComponent>.requireOneOfEachKind() {
    val twice = groupBy { it.address().type }.filterValues { it.size > 1 }.keys
    require(twice.isEmpty()) { "An item sets each component once, but these are set twice: ${twice.written()}." }
}

private fun Set<ComponentType>.written(): String = map { it.key }.sorted().joinToString()

const val ITEM_COMPONENTS_TYPE_ID = "01a2ad93a96272a29778d6a9cdba535d"

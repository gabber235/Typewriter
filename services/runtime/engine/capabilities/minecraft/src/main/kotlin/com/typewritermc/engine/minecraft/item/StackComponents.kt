package com.typewritermc.engine.minecraft.item

import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.NamespacedKey
import com.typewritermc.expression.literal
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import kotlin.time.Duration

// How an item stacks, wears, is enchanted and is used. Fields keep the game's meaning, and each check is the game's own.

/** How many of the item fit in one slot. */
@TypewriterType(id = MAX_STACK_SIZE_TYPE_ID)
@TypewriterDisplay(description = "Choose how many items fit in one slot, from 1 to 99.", icon = "mdi:layers-triple-outline")
data class MaxStackSize(
    val amount: Int,
) : ItemComponent {
    init {
        require(amount in 1..99) { "A stack holds at most 1 to 99 items, not $amount." }
    }

    override fun address() = Companion

    companion object : ComponentAddress<MaxStackSize>("max_stack_size", MaxStackSize::class.java)
}

/** How much damage the item takes before it breaks. */
@TypewriterType(id = MAX_DAMAGE_TYPE_ID)
@TypewriterDisplay(description = "How much damage the item takes before it breaks.", icon = "mdi:heart-half-full")
data class MaxDamage(
    val amount: Int,
) : ItemComponent {
    init {
        require(amount > 0) { "An item breaks after at least 1 damage, not $amount." }
    }

    override fun address() = Companion

    companion object : ComponentAddress<MaxDamage>("max_damage", MaxDamage::class.java)
}

/** How much damage the item has taken so far. */
@TypewriterType(id = DAMAGE_TAKEN_TYPE_ID)
@TypewriterDisplay(description = "Sets how much durability the item has already lost.", icon = "mdi:heart-broken-outline")
data class DamageTaken(
    val amount: Int,
) : ItemComponent {
    init {
        require(amount >= 0) { "An item cannot have taken $amount damage." }
    }

    override fun address() = Companion

    companion object : ComponentAddress<DamageTaken>("damage", DamageTaken::class.java)
}

/** The item never takes damage. */
@TypewriterType(id = UNBREAKABLE_TYPE_ID)
@TypewriterDisplay(description = "The item never takes damage.", icon = "mdi:shield-star-outline")
data object Unbreakable : ItemComponent {
    override fun address() = Address

    object Address : ComponentAddress<Unbreakable>("unbreakable", Unbreakable::class.java)
}

/** How many extra levels the next anvil repair costs. */
@TypewriterType(id = REPAIR_COST_TYPE_ID)
@TypewriterDisplay(description = "Adds this many levels to the cost of the next repair at an anvil.", icon = "mdi:anvil")
data class RepairCost(
    val levels: Int,
) : ItemComponent {
    init {
        require(levels >= 0) { "A repair cannot cost $levels levels." }
    }

    override fun address() = Companion

    companion object : ComponentAddress<RepairCost>("repair_cost", RepairCost::class.java)
}

/** How well the item takes enchantments at an enchanting table. */
@TypewriterType(id = ENCHANTABLE_TYPE_ID)
@TypewriterDisplay(description = "Higher values give the item a better chance of strong enchantments at an " +
    "enchanting table.", icon = "mdi:auto-fix")
data class Enchantable(
    val value: Int,
) : ItemComponent {
    init {
        require(value > 0) { "Enchantability starts at 1, not $value." }
    }

    override fun address() = Companion

    companion object : ComponentAddress<Enchantable>("enchantable", Enchantable::class.java)
}

/** The enchantments at work on the item, each with its level. */
@TypewriterType(id = ENCHANTMENTS_TYPE_ID)
@TypewriterDisplay(description = "These take effect on the item. Choose a level from 1 to 255 for each one.", icon = "mdi:creation")
data class Enchantments(
    val levels: Map<Enchantment, Int>,
) : ItemComponent {
    init {
        levels.requireLevels()
    }

    override fun address() = Companion

    companion object : ComponentAddress<Enchantments>("enchantments", Enchantments::class.java)
}

/** The enchantments a book holds for an anvil. They do nothing on the item itself. */
@TypewriterType(id = STORED_ENCHANTMENTS_TYPE_ID)
@TypewriterDisplay(
    description = "Players can use an anvil to put these on another item. They have no effect on the book itself.",
    icon = "mdi:book-open-variant",
)
data class StoredEnchantments(
    val levels: Map<Enchantment, Int>,
) : ItemComponent {
    init {
        levels.requireLevels()
    }

    override fun address() = Companion

    companion object : ComponentAddress<StoredEnchantments>("stored_enchantments", StoredEnchantments::class.java)
}

/** What eating the item gives. Whether it can be eaten at all is another component. */
@TypewriterType(id = FOOD_TYPE_ID)
@TypewriterDisplay(
    description = "Sets how much hunger the item restores. This alone does not let players eat it.",
    icon = "mdi:food-drumstick-outline",
)
data class Food(
    val nutrition: Int,
    val saturation: Float,
    val canAlwaysEat: Boolean,
) : ItemComponent {
    init {
        require(nutrition >= 0) { "Food cannot give $nutrition nutrition." }
        require(saturation.isFinite()) { "Saturation must be finite." }
    }

    override fun address() = Companion

    companion object : ComponentAddress<Food>("food", Food::class.java)
}

/** How long the item rests after use. Items with the same [group] rest together; without one it is the item's type. */
@TypewriterType(id = USE_COOLDOWN_TYPE_ID)
@TypewriterDisplay(description = "Sets how long the player must wait before using the item again.", icon = "mdi:timer-sand")
data class UseCooldown(
    val time: Duration,
    val group: NamespacedKey?,
) : ItemComponent {
    init {
        require(time.isPositive() && time.isFinite()) { "A cooldown must take some time." }
    }

    override fun address() = Companion

    companion object : ComponentAddress<UseCooldown>("use_cooldown", UseCooldown::class.java)
}

object UseCooldownAuthoring : Authoring {
    val useCooldownView =
        UseCooldownDefinition.presentation {
            time { label("Time") }
            group {
                label("Group")
                description(literal("Items in the same group share the wait. Leave this empty to share it only with items of the " +
                    "same type."))
            }
            remainingFields()
        }
}

/** What a weapon costs to hit with, and for how long a hit keeps the other player from blocking. */
@TypewriterType(id = WEAPON_TYPE_ID)
@TypewriterDisplay(
    description = "Sets how much durability each hit costs and how long it stops the other player from blocking.",
    icon = "mdi:sword",
)
data class Weapon(
    val itemDamagePerAttack: Int,
    val disableBlockingFor: Duration,
) : ItemComponent {
    init {
        require(itemDamagePerAttack >= 0) { "An attack cannot cost $itemDamagePerAttack damage." }
        require(!disableBlockingFor.isNegative() && disableBlockingFor.isFinite()) { "Blocking cannot stop for $disableBlockingFor." }
    }

    override fun address() = Companion

    companion object :
        ComponentAddress<Weapon>("weapon", Weapon::class.java, Availability(since = GameVersion(1, 21, 5)))
}

/** How far an attack must be charged before it counts, from 0 to 1. */
@TypewriterType(id = MINIMUM_ATTACK_CHARGE_TYPE_ID)
@TypewriterDisplay(description = "Choose how much an attack must charge to count. Use 0 for no wait or 1 for a " +
    "full charge.", icon = "mdi:gauge")
data class MinimumAttackCharge(
    val charge: Float,
) : ItemComponent {
    init {
        require(charge in 0f..1f) { "An attack charge lies between 0 and 1, not at $charge." }
    }

    override fun address() = Companion

    companion object :
        ComponentAddress<MinimumAttackCharge>(
            "minimum_attack_charge",
            MinimumAttackCharge::class.java,
            Availability(since = GameVersion(1, 21, 11)),
        )
}

/** Wearing the item lets a player glide. */
@TypewriterType(id = GLIDER_TYPE_ID)
@TypewriterDisplay(description = "Lets the player glide while wearing the item.", icon = "mdi:paragliding")
data object Glider : ItemComponent {
    override fun address() = Address

    object Address : ComponentAddress<Glider>("glider", Glider::class.java)
}

/** Shot as a projectile, the item cannot be picked up again in survival. */
@TypewriterType(id = INTANGIBLE_PROJECTILE_TYPE_ID)
@TypewriterDisplay(description = "Players in Survival cannot pick up this item after someone shoots it.", icon = "mdi:ghost-outline")
data object IntangibleProjectile : ItemComponent {
    override fun address() = Address

    object Address : ComponentAddress<IntangibleProjectile>("intangible_projectile", IntangibleProjectile::class.java)
}

private fun Map<Enchantment, Int>.requireLevels() =
    forEach { (enchantment, level) ->
        require(level in 1..255) { "An enchantment level lies between 1 and 255, but `${enchantment.key}` has $level." }
    }

const val MAX_STACK_SIZE_TYPE_ID = "01a2ad93a96277af8ed2a2ce5781ea73"
const val MAX_DAMAGE_TYPE_ID = "01a2ad93a9627cbf8d7fecc57b195c83"
const val DAMAGE_TAKEN_TYPE_ID = "01a2ad93a962703a90c913bf58d1bf20"
const val UNBREAKABLE_TYPE_ID = "01a2ad93a9627a6fa6595ee0777c7024"
const val REPAIR_COST_TYPE_ID = "01a2ad93a96271529a6fd5bd234789b1"
const val ENCHANTABLE_TYPE_ID = "01a2ad93a96277ca8f8f5ef07e728af8"
const val ENCHANTMENTS_TYPE_ID = "01a2ad93a9627314bcbb51669d8b3c37"
const val STORED_ENCHANTMENTS_TYPE_ID = "01a2ad93a962762f958d1732526b89d0"
const val FOOD_TYPE_ID = "01a2ad93a9627c5cbabf20c4d5a46cdc"
const val USE_COOLDOWN_TYPE_ID = "01a2ad93a96277faa91ef585a563f647"
const val WEAPON_TYPE_ID = "01a2ad93a962756fa951ee6d612be4da"
const val MINIMUM_ATTACK_CHARGE_TYPE_ID = "01a2ad93a962722792fdd0222f051ec1"
const val GLIDER_TYPE_ID = "01a2ad93a9627611af703c54947b16ed"
const val INTANGIBLE_PROJECTILE_TYPE_ID = "01a2ad93a96278e988d7790983160bb4"

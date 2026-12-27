package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.AccountId
import com.typewritermc.engine.minecraft.item.ComponentTest
import com.typewritermc.engine.minecraft.item.DecimalRange
import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemComponents
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.item.PotDecorations
import com.typewritermc.engine.minecraft.item.SavedBlockEntity
import com.typewritermc.engine.minecraft.item.SavedData
import com.typewritermc.engine.minecraft.item.SavedEntity
import com.typewritermc.engine.minecraft.item.WholeRange
import com.typewritermc.engine.minecraft.key.BlockEntityType
import com.typewritermc.engine.minecraft.key.EntityType
import com.typewritermc.engine.minecraft.space.BlockLocation
import com.typewritermc.engine.minecraft.space.World
import java.util.UUID

// The values whose tags follow no rule the shapes file can state.

/** Plugin data inside a test. The game saves it there as commands write it, and reads both forms. */
internal object DataCodec :
    PlainCodec<Nbt.Compound>(
        { tag ->
            val data = if (tag is Nbt.Text) parseSnbt(tag.value) else tag
            data as? Nbt.Compound ?: refuse("This is not a set of fields.")
        },
        { it },
    )

internal object WholeRangeCodec :
    PlainCodec<WholeRange>(
        { tag ->
            if (tag is Nbt.Compound) {
                tag.fields { WholeRange(optional("min", Nbt::wholeNumber), optional("max", Nbt::wholeNumber)) }
            } else {
                tag.wholeNumber().let { WholeRange(it, it) }
            }
        },
        { range -> compound("min" to range.min?.let(Nbt::IntValue), "max" to range.max?.let(Nbt::IntValue)) },
    )

internal object DecimalRangeCodec :
    PlainCodec<DecimalRange>(
        { tag ->
            if (tag is Nbt.Compound) {
                tag.fields { DecimalRange(optional("min") { it.anyDecimal() }, optional("max") { it.anyDecimal() }) }
            } else {
                tag.anyDecimal().let { DecimalRange(it, it) }
            }
        },
        { range -> compound("min" to range.min?.let(Nbt::DoubleValue), "max" to range.max?.let(Nbt::DoubleValue)) },
    )

private fun Nbt.anyDecimal(): Double = (this as? Nbt.DoubleValue ?: refuse("This is not a decimal number.")).value

internal object AccountCodec :
    PlainCodec<AccountId>(
        { tag ->
            val parts = tag.elements().map(Nbt::wholeNumber)
            if (parts.size != ACCOUNT_PARTS) refuse("This is not the id of an account.")
            AccountId.of(UUID(parts[0] joined parts[1], parts[2] joined parts[3]))
        },
        { account ->
            val id = UUID.fromString(account.id)
            val halves = listOf(id.mostSignificantBits, id.leastSignificantBits)
            Nbt.Ints(halves.flatMap { listOf((it ushr Int.SIZE_BITS).toInt(), it.toInt()) })
        },
    )

private const val ACCOUNT_PARTS = 4

private infix fun Int.joined(low: Int): Long = (toLong() shl Int.SIZE_BITS) or low.toUInt().toLong()

internal object BlockLocationCodec :
    PlainCodec<BlockLocation>(
        { tag ->
            tag.fields {
                val world = required("dimension") { World.of(it.string()) }
                val position = required("pos") { it.each(Nbt::wholeNumber) }
                if (position.size != AXES) refuse("A block has $AXES coordinates, not ${position.size}.")
                BlockLocation(world, position[0], position[1], position[2])
            }
        },
        { block -> compound("dimension" to Nbt.Text(block.world.key), "pos" to Nbt.Ints(listOf(block.x, block.y, block.z))) },
    )

private const val AXES = 3

private const val TYPE = "id"

/** The saved type among the fields of this data, and the data without it. */
private fun Nbt.typed(): Pair<String, Nbt.Compound> {
    val fields = (this as? Nbt.Compound ?: refuse("This is not a set of fields.")).values
    val type = fields[TYPE] ?: refuse("This data does not say what it is of.")
    return at(TYPE) { type.string() } to Nbt.Compound(fields - TYPE)
}

private fun Nbt.Compound.with(type: String): Nbt = Nbt.Compound(mapOf(TYPE to Nbt.Text(type)) + values)

internal object SavedEntityCodec : TagCodec<SavedEntity>() {
    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): SavedEntity = tag.typed().let { (type, data) -> SavedEntity(EntityType.of(type), data, tags.version) }

    override fun write(
        value: SavedEntity,
        tags: ItemTags,
    ): Nbt = value.data.with(value.type.key)
}

internal object SavedBlockEntityCodec : TagCodec<SavedBlockEntity>() {
    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): SavedBlockEntity = tag.typed().let { (type, data) -> SavedBlockEntity(BlockEntityType.of(type), data, tags.version) }

    override fun write(
        value: SavedBlockEntity,
        tags: ItemTags,
    ): Nbt = value.data.with(value.type.key)
}

internal object SavedDataCodec : TagCodec<SavedData>() {
    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): SavedData = SavedData(tag as? Nbt.Compound ?: refuse("This is not a set of fields."), tags.version)

    override fun write(
        value: SavedData,
        tags: ItemTags,
    ): Nbt = value.data
}

internal object TestsCodec : TagCodec<Set<ComponentTest>>() {
    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): Set<ComponentTest> =
        (tag as? Nbt.Compound ?: refuse("This is not a set of tests."))
            .values.entries
            .mapTo(LinkedHashSet()) { (key, test) -> at(key) { ComponentTestCodec.read(key, test, tags) } }

    override fun write(
        value: Set<ComponentTest>,
        tags: ItemTags,
    ): Nbt =
        Nbt.Compound(
            value.associate { test ->
                val key = ComponentTestCodec.key(test)
                key to at(key) { ComponentTestCodec.write(test, tags) }
            },
        )
}

/**
 * The sides of a pot. Before [POTS_BY_SIDE] this was a list of only item keys, where a brick stands for a side without
 * anything, so no more than that can be kept there.
 */
internal object PotDecorationsCodec : TagCodec<PotDecorations>() {
    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): PotDecorations {
        if (tags.version >= POTS_BY_SIDE) {
            return tag.fields {
                fun side(name: String) = optional(name) { tags.item(it) }
                PotDecorations(side("back"), side("left"), side("right"), side("front"))
            }
        }
        val sides = tag.each { side -> side.string().takeUnless { it == BRICK }?.let { tags.item(Nbt.Text(it)) } }
        if (sides.size > SIDES) refuse("A pot has $SIDES sides, not ${sides.size}.")
        return PotDecorations(sides.getOrNull(0), sides.getOrNull(1), sides.getOrNull(2), sides.getOrNull(3))
    }

    override fun write(
        value: PotDecorations,
        tags: ItemTags,
    ): Nbt {
        val sides = listOf("back" to value.back, "left" to value.left, "right" to value.right, "front" to value.front)
        if (tags.version >= POTS_BY_SIDE) {
            return Nbt.Compound(sides.mapNotNull { (name, item) -> item?.let { name to at(name) { tags.tag(it) } } }.toMap())
        }
        return Nbt.Items(sides.map { (name, item) -> at(name) { Nbt.Text(item?.let { tags.onlyKey(it) } ?: BRICK) } })
    }

    /** The key of [item], when that says everything about it. */
    private fun ItemTags.onlyKey(item: Item): String {
        val alone = item(tag(item))
        if (alone.amount != 1 || alone.components != ItemComponents.Inherited()) {
            refuse("Before Minecraft $POTS_BY_SIDE a side keeps only the type of its item.")
        }
        return alone.type.key
    }

    private const val BRICK = "minecraft:brick"
    private const val SIDES = 4
    private val POTS_BY_SIDE = GameVersion(26, 3)
}

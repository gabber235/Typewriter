package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.ComponentAddress
import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemComponent
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.item.TICK_MILLISECONDS
import com.typewritermc.engine.minecraft.key.KeyKind
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.types.Color
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

// The parts the generated adapters are put together from. Each turns one kind of value into the tag the newest release
// saves it as, and back.

internal abstract class TagCodec<T> {
    abstract fun read(
        tag: Nbt,
        tags: ItemTags,
    ): T

    abstract fun write(
        value: T,
        tags: ItemTags,
    ): Nbt
}

/** A value saved as the fields of a compound. A field nobody reads is refused. */
internal abstract class RecordCodec<T> : TagCodec<T>() {
    protected abstract fun FieldReader.read(): T

    protected abstract fun FieldWriter.write(value: T)

    /** Reads this value from fields it shares with something else, such as the field that says which kind it is. */
    fun readFields(fields: FieldReader): T = fields.read()

    fun writeFields(
        fields: FieldWriter,
        value: T,
    ) = fields.write(value)

    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): T = tag.fields { readFields(FieldReader(this, tags)) }

    override fun write(
        value: T,
        tags: ItemTags,
    ): Nbt = FieldWriter(tags).also { writeFields(it, value) }.tag()
}

/** A record the game also saves as only its field [whole] when it has no other. */
internal abstract class BareOrRecordCodec<T>(
    private val whole: String,
) : RecordCodec<T>() {
    protected abstract fun bare(
        tag: Nbt,
        tags: ItemTags,
    ): T

    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): T = if (tag is Nbt.Compound && whole in tag.values) super.read(tag, tags) else bare(tag, tags)
}

internal class FieldReader(
    private val fields: NbtFields,
    private val tags: ItemTags,
) {
    fun <T> required(
        name: String,
        codec: TagCodec<T>,
    ): T {
        if (!fields.has(name)) refuse("The field `$name` is missing.")
        // The codec itself can read null, which is only missing when the field is.
        @Suppress("UNCHECKED_CAST")
        return fields.optional(name) { codec.read(it, tags) } as T
    }

    fun <T : Any> optional(
        name: String,
        codec: TagCodec<T>,
    ): T? = fields.optional(name) { codec.read(it, tags) }

    /** The value of the field, or [missing] when the game left it out. */
    fun <T> optional(
        name: String,
        codec: TagCodec<T>,
        missing: () -> T,
    ): T = if (fields.has(name)) required(name, codec) else missing()
}

internal class FieldWriter(
    private val tags: ItemTags,
) {
    private val fields = LinkedHashMap<String, Nbt>()

    /** Writes [value], unless the server is of a release without the field. The item was already refused if that loses anything. */
    fun <T> put(
        name: String,
        codec: TagCodec<T>,
        value: T,
        since: GameVersion? = null,
        before: GameVersion? = null,
    ) {
        if (since != null && tags.version < since) return
        if (before != null && tags.version >= before) return
        fields[name] = at(name) { codec.write(value, tags) }
    }

    fun <T : Any> putIfSet(
        name: String,
        codec: TagCodec<T>,
        value: T?,
        since: GameVersion? = null,
        before: GameVersion? = null,
    ) {
        if (value != null) put(name, codec, value, since, before)
    }

    fun tag(): Nbt = Nbt.Compound(fields)
}

/** The name a span of releases saves one value of a choice under. */
internal class SavedChoice<T>(
    val name: String,
    val value: T,
    private val since: GameVersion? = null,
    private val before: GameVersion? = null,
) {
    fun isIn(version: GameVersion): Boolean = (since == null || version >= since) && (before == null || version < before)
}

internal abstract class ChoiceCodec<T>(
    private val choices: List<SavedChoice<T>>,
    /** Whether the game saves the number of the value instead of its name. */
    private val isNumbered: Boolean = false,
) : TagCodec<T>() {
    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): T {
        val name = if (isNumbered) tag.wholeNumber().toString() else tag.string()
        val choice = choices.find { it.name == name && it.isIn(tags.version) } ?: refuse("Typewriter does not know the value `$name`.")
        return choice.value
    }

    override fun write(
        value: T,
        tags: ItemTags,
    ): Nbt {
        val choice = choices.find { it.value == value && it.isIn(tags.version) }
        if (choice == null) refuse("Minecraft ${tags.version} has no `$value` here.")
        return if (isNumbered) Nbt.IntValue(choice.name.toInt()) else Nbt.Text(choice.name)
    }
}

/** What a group is saved as: one tag, or keys. */
internal sealed interface GroupName {
    class Tag(
        val key: String,
    ) : GroupName

    class Keys(
        val keys: List<String>,
    ) : GroupName
}

/** Some keys of one registry. The game saves a tag with a hash before it, and a single key without a list. */
internal abstract class GroupCodec<T> : TagCodec<T>() {
    protected abstract fun tagged(tag: String): T

    protected abstract fun listed(keys: List<String>): T

    protected abstract fun name(value: T): GroupName

    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): T =
        when {
            tag !is Nbt.Text -> listed(tag.each(Nbt::string))
            tag.value.startsWith('#') -> tagged(tag.value)
            else -> listed(listOf(tag.value))
        }

    override fun write(
        value: T,
        tags: ItemTags,
    ): Nbt =
        when (val name = name(value)) {
            is GroupName.Tag -> Nbt.Text("#${name.key}")
            is GroupName.Keys -> Nbt.Items(name.keys.map(Nbt::Text))
        }
}

/** Values the game saves as a compound with a key for each, where the key says what the value is. */
internal abstract class KeyedCodec<T> {
    abstract fun read(
        key: String,
        tag: Nbt,
        tags: ItemTags,
    ): T

    abstract fun key(value: T): String

    abstract fun write(
        value: T,
        tags: ItemTags,
    ): Nbt
}

/** A list. The game saves a list of one without a list around it where that [isCompact]. */
internal class ListCodec<T>(
    private val element: TagCodec<T>,
    private val isCompact: Boolean = false,
) : TagCodec<List<T>>() {
    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): List<T> = if (isCompact && tag !is Nbt.Items) listOf(element.read(tag, tags)) else tag.each { element.read(it, tags) }

    override fun write(
        value: List<T>,
        tags: ItemTags,
    ): Nbt = Nbt.Items(value.mapIndexed { place, each -> at(place.toString()) { element.write(each, tags) } })
}

/** Values by a key that is saved as text. */
internal class MapCodec<K, V>(
    private val key: TagCodec<K>,
    private val value: TagCodec<V>,
) : TagCodec<Map<K, V>>() {
    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): Map<K, V> {
        val saved = (tag as? Nbt.Compound ?: refuse("This is not a set of fields.")).values
        val read = saved.entries.associate { (name, inside) -> at(name) { key.read(Nbt.Text(name), tags) to value.read(inside, tags) } }
        if (read.size < saved.size) refuse("Two of these have the same key.")
        return read
    }

    override fun write(
        value: Map<K, V>,
        tags: ItemTags,
    ): Nbt =
        Nbt.Compound(
            value.entries.associate { (each, inside) ->
                val name = key.write(each, tags).string()
                name to at(name) { this.value.write(inside, tags) }
            },
        )
}

internal class KeyCodec<K : Any>(
    private val kind: KeyKind<K>,
    private val name: (K) -> String,
) : TagCodec<K>() {
    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): K = kind.of(tag.string())

    override fun write(
        value: K,
        tags: ItemTags,
    ): Nbt = Nbt.Text(name(value))
}

/** A value whose tag is the same on every server. */
internal abstract class PlainCodec<T>(
    private val reading: (Nbt) -> T,
    private val writing: (T) -> Nbt,
) : TagCodec<T>() {
    final override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): T = reading(tag)

    final override fun write(
        value: T,
        tags: ItemTags,
    ): Nbt = writing(value)
}

internal object FlagCodec : PlainCodec<Boolean>(Nbt::flag, { it.tag() })

internal object WholeCodec : PlainCodec<Int>(Nbt::wholeNumber, Nbt::IntValue)

/** The game keeps these in one byte and reads it without a sign. */
internal object UnsignedByteCodec :
    PlainCodec<Int>(
        { tag -> (tag as? Nbt.ByteValue ?: refuse("This is not a small whole number.")).value.toInt() and 0xFF },
        { Nbt.ByteValue(it.toByte()) },
    )

internal object LongCodec :
    PlainCodec<Long>(
        { tag -> (tag as? Nbt.LongValue)?.value ?: tag.wholeNumber().toLong() },
        Nbt::LongValue,
    )

internal object DecimalCodec : PlainCodec<Float>(Nbt::decimal, Nbt::FloatValue)

internal object DoubleCodec :
    PlainCodec<Double>(
        { tag -> (tag as? Nbt.DoubleValue ?: refuse("This is not a decimal number.")).value },
        Nbt::DoubleValue,
    )

internal object StringCodec : PlainCodec<String>(Nbt::string, Nbt::Text)

internal object ColorCodec : PlainCodec<Color>(Nbt::color, { it.tag() })

internal object SecondsCodec : PlainCodec<Duration>(Nbt::duration, { it.tag() })

internal object TicksCodec : PlainCodec<Duration>({ it.wholeNumber().ticks() }, { it.ticksTag() })

/** A time in ticks that is null when it never ends, which the game saves as -1. */
internal object EndlessCodec :
    PlainCodec<Duration?>(
        { tag -> tag.wholeNumber().takeUnless { it == ENDLESS }?.ticks() },
        { it?.ticksTag() ?: Nbt.IntValue(ENDLESS) },
    )

private const val ENDLESS = -1

private fun Int.ticks(): Duration = (this * TICK_MILLISECONDS).milliseconds

private fun Duration.ticksTag(): Nbt = Nbt.IntValue(Math.toIntExact(inWholeMilliseconds / TICK_MILLISECONDS))

internal object RichTextCodec : TagCodec<RichText>() {
    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): RichText = tags.text(tag)

    override fun write(
        value: RichText,
        tags: ItemTags,
    ): Nbt = tags.tag(value)
}

internal object ItemCodec : TagCodec<Item>() {
    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): Item = tags.item(tag)

    override fun write(
        value: Item,
        tags: ItemTags,
    ): Nbt = tags.tag(value)
}

internal object ComponentsCodec : TagCodec<Set<ItemComponent>>() {
    override fun read(
        tag: Nbt,
        tags: ItemTags,
    ): Set<ItemComponent> = tags.components(tag)

    override fun write(
        value: Set<ItemComponent>,
        tags: ItemTags,
    ): Nbt = tags.tag(value)
}

/** An adapter for a component that is saved as what [codec] makes of one [value] in it. */
internal fun <C : ItemComponent, T> component(
    address: ComponentAddress<C>,
    codec: TagCodec<T>,
    create: (T) -> C,
    value: (C) -> T,
) = ComponentAdapter(address, read = { create(codec.read(it, this)) }, write = { codec.write(value(it), this) })

internal fun <C : ItemComponent> component(
    address: ComponentAddress<C>,
    codec: TagCodec<C>,
) = component(address, codec, { it }, { it })

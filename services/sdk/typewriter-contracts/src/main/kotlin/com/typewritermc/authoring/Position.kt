package com.typewritermc.authoring

import com.typewritermc.types.FORMULA_USE
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.catalog.VAR_COMPUTED_CASE
import com.typewritermc.types.catalog.VAR_DEFINITION
import com.typewritermc.types.catalog.VAR_VALUE_CASE
import com.typewritermc.types.field
import com.typewritermc.types.fieldMap
import com.typewritermc.types.function
import com.typewritermc.types.items
import com.typewritermc.types.named
import com.typewritermc.types.payload
import com.typewritermc.types.record
import com.typewritermc.types.rows
import com.typewritermc.types.storedUse
import com.typewritermc.types.unknownVariant
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.LinkResolvedRepresentation
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.MapRow
import skirout.editor.v1.type_catalog.MappingResolvedRepresentation
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.RecordResolvedRepresentation
import skirout.editor.v1.type_catalog.ResolvedField
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.SequenceResolvedRepresentation
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * A position in a stored value: the type its schema [declared] there, the [value] stored there (unfilled when nothing
 * is), where it sits, and how many positions lie above it. Every walk over a stored value reaches its positions by
 * [open]ing them, so one rule decides what lies below a position and whether its value fits there.
 *
 * Below the plain value of a `Var` any part may hold a formula instead, which reads that Var's context, [enclosing]
 * here. Such a part is [computed]: it reads as a computed `Var` of its schema type, and [declared] says so. Null
 * [enclosing] means no Var holds this position, so its value stays as the schema declares it.
 */
data class Position(
    val declared: TypeUse,
    val value: DataValue,
    val at: ValueLocation,
    val depth: Int = 0,
    val enclosing: List<FunctionParameterUse>? = null,
    val computed: Boolean = false,
) {
    /** The type the value here has: a stored named value's own type, else the declared one. */
    val actual: TypeUse get() = (value as? DataValue.NamedWrapper)?.actualType?.use ?: declared

    /** Whether this position lies deeper than any authored value may nest, so nothing reads it or what lies below. */
    val tooDeep: Boolean get() = depth > MAX_AUTHORED_VALUE_DEPTH

    /**
     * The position one step below this one, whose schema declares [declared] and which holds [value]. The value of a
     * plain Var takes no formula of its own, since the Var around it already has one, and a position that declares a
     * function or a Var takes its formulas its own way.
     */
    fun below(
        declared: TypeUse,
        value: DataValue,
        at: ValueLocation,
    ): Position {
        val holder = actual.named?.definition
        val enclosing =
            when (holder) {
                VAR_VALUE_CASE -> contextOfVar
                VAR_COMPUTED_CASE, FORMULA_USE.definition -> null
                else -> enclosing
            }
        val computed = enclosing != null && holder != VAR_VALUE_CASE && value.isComputed && declared.takesFormula
        return Position(
            declared = if (computed) declared.varReading(enclosing.orEmpty()) else declared,
            value = value,
            at = at,
            depth = depth + 1,
            enclosing = enclosing,
            computed = computed,
        )
    }

    /** What the formulas of the Var here read: as its schema declares it, else as its value says. */
    private val contextOfVar: List<FunctionParameterUse>?
        get() {
            val use = declared.expected.named?.takeIf { it.definition == VAR_DEFINITION } ?: actual.named
            return use
                ?.arguments
                ?.getOrNull(1)
                ?.function
                ?.context
        }
}

/** Whether this is a stored `Var.Computed`, whatever its position declares. */
private val DataValue.isComputed: Boolean
    get() = (this as? DataValue.NamedWrapper)?.actualType?.definition == VAR_COMPUTED_CASE

/** Whether a part of a plain Var declared as this may hold a formula in place of its value. */
private val TypeUse.takesFormula: Boolean
    get() {
        val held = if (this is TypeUse.NullableWrapper) value.value else this
        return held !is TypeUse.FunctionWrapper && held.named?.definition != VAR_DEFINITION
    }

/** The Var of this type whose formulas read [context]. */
private fun TypeUse.varReading(context: List<FunctionParameterUse>): TypeUse =
    VAR_DEFINITION.use(listOf(this, TypeUse.createFunction(context = context, parameters = emptyList(), result = this)))

/** How the value at a position stands against the type its position declares. */
sealed interface Standing {
    data object Fits : Standing

    /** The value is not of its position's type; [code] says how, as fit reports it. */
    sealed interface Unfit : Standing {
        val code: String
    }

    /**
     * The value names an own type its position cannot read. What lies below still follows that own type, so a reader
     * that keeps the value reads its links where its own type puts them.
     */
    data class Foreign(
        override val code: String,
    ) : Unfit

    /** The value carries no own type, or is null, where its position declares one or no null; what lies below follows the declared type. */
    data class Bare(
        override val code: String,
    ) : Unfit

    /** The position lies deeper than any authored value may nest. */
    data object TooDeep : Unfit {
        override val code = "value_depth_limit"
    }
}

/**
 * A position opened under a catalog: what lies below it, by the value's own type when it has one and that type
 * resolves, and how its value stands against the declared type. Structure and verdict are apart, so each reader states
 * whether it goes below a value that does not fit: fit never does, link slots do, link evidence records a form there.
 */
sealed class Opened(
    val position: Position,
    /** The representation of the type that structures this position, or null when that type does not resolve. */
    val shape: ResolvedRepresentation?,
    /** The value read under [shape]: a named value's payload, else the value itself. */
    protected val payload: DataValue,
    judge: () -> Standing,
) {
    /** Judged when asked, so a reader that keeps every value pays nothing for the verdict. */
    val standing: Standing by lazy(LazyThreadSafetyMode.NONE, judge)

    /**
     * Whether the value here can be read as its position's type: the type that structures it resolves and its own
     * type, when it names one, is one the position reads. A bare value counts as readable; whether it fits is [standing]'s.
     */
    val readable: Boolean get() = shape != null && standing !is Standing.Foreign

    /**
     * The position one step below this one on the way to [path], which lies at or below this position: the field,
     * the item, or the key or value of a map row it names next, by [shape], holding what is stored there or unfilled.
     * It builds that one position and never its siblings. Null below an [Opaque] value, when [shape] has no such part,
     * or when [path] stops at a map row.
     */
    fun toward(path: ValuePath): Position? {
        if (this is Opaque) return null
        val index = position.at.path.segments.size
        val segment = path.segments.getOrNull(index) ?: return null
        val located = LocatedPortableValue.Value(payload).child(segment, ValuePath.root)
        return when (segment) {
            is PathSegment.FieldWrapper -> fieldToward(segment, located)
            is PathSegment.ItemWrapper -> itemToward(segment, located, path.segments.getOrNull(index + 1))
            PathSegment.MAP_KEY, PathSegment.MAP_VALUE -> null
            else -> unknownVariant(segment)
        }
    }

    private fun fieldToward(
        segment: PathSegment.FieldWrapper,
        located: LocatedPortableValue,
    ): Position? {
        val record = (shape as? ResolvedRepresentation.RecordWrapper)?.value ?: return null
        val field = record.fields.firstOrNull { it.key == segment.value.name } ?: return null
        return if (this is Record) field(field) else fieldBelow(field, located.storedValue)
    }

    /** The item [segment] names; for a map, the key or value of its row that [part] picks. */
    private fun itemToward(
        segment: PathSegment.ItemWrapper,
        located: LocatedPortableValue,
        part: PathSegment?,
    ): Position? =
        when (val shape = shape) {
            is ResolvedRepresentation.SequenceWrapper -> {
                itemBelow(shape.value, segment.id, located.storedValue)
            }

            is ResolvedRepresentation.MappingWrapper -> {
                val row = (located as? LocatedPortableValue.Row)?.row
                when (part) {
                    PathSegment.MAP_KEY -> keyBelow(shape.value, segment.id, row?.key ?: DataValue.UNFILLED)
                    PathSegment.MAP_VALUE -> valueBelow(shape.value, segment.id, row?.value ?: DataValue.UNFILLED)
                    else -> null
                }
            }

            else -> {
                null
            }
        }

    /** The position of [field] below this one, holding [stored]: the one place a field position is built. */
    protected fun fieldBelow(
        field: ResolvedField,
        stored: DataValue,
    ): Position = position.below(field.type, stored, position.at.field(field.key))

    /** The position of item [id] of a [sequence] below this one, holding [stored]: the one place an item position is built. */
    protected fun itemBelow(
        sequence: SequenceResolvedRepresentation,
        id: ItemId,
        stored: DataValue,
    ): Position = position.below(sequence.item, stored, position.at.item(id))

    /** The position of the key of row [id] of a [mapping] below this one, holding [stored]. */
    protected fun keyBelow(
        mapping: MappingResolvedRepresentation,
        id: ItemId,
        stored: DataValue,
    ): Position = position.below(mapping.key, stored, position.at.item(id).mapKey())

    /** The position of the value of row [id] of a [mapping] below this one, holding [stored]. */
    protected fun valueBelow(
        mapping: MappingResolvedRepresentation,
        id: ItemId,
        stored: DataValue,
    ): Position = position.below(mapping.value, stored, position.at.item(id).mapValue())

    /** Nothing is stored here yet: the value is unfilled, or a named value whose payload is. [shape] stays visible. */
    class Unfilled internal constructor(
        position: Position,
        shape: ResolvedRepresentation?,
        judge: () -> Standing,
    ) : Opened(position, shape, DataValue.UNFILLED, judge)

    /** A null value; [shape] is the declared type's. */
    class Null internal constructor(
        position: Position,
        shape: ResolvedRepresentation?,
        judge: () -> Standing,
    ) : Opened(position, shape, DataValue.NULL, judge)

    /** A scalar [value] of [kind]; [named] is the type it is the payload of, such as an enum or a value class, when it is one. */
    class Scalar internal constructor(
        position: Position,
        shape: ResolvedRepresentation,
        val value: DataValue,
        val kind: ScalarKind,
        val named: TypeUse?,
        judge: () -> Standing,
    ) : Opened(position, shape, value, judge)

    /** A stored [link]; [slot] is the link its type declares here, its endpoint and the resources it may point at. */
    class Link internal constructor(
        position: Position,
        val slot: LinkResolvedRepresentation,
        val link: DataValue.LinkWrapper,
        judge: () -> Standing,
    ) : Opened(position, ResolvedRepresentation.LinkWrapper(slot), link, judge)

    /** A value with stored positions below it. */
    sealed class Branch(
        position: Position,
        shape: ResolvedRepresentation,
        payload: DataValue,
        judge: () -> Standing,
    ) : Opened(position, shape, payload, judge) {
        /** Every position one level below, built as it is asked for. */
        abstract val children: Sequence<Position>
    }

    /** A [record] with the [fields] its type declares; [actual] is the type that declares them, field keys expanded. */
    class Record internal constructor(
        position: Position,
        representation: RecordResolvedRepresentation,
        val actual: TypeUse,
        val record: DataValue.RecordWrapper,
        judge: () -> Standing,
    ) : Branch(position, ResolvedRepresentation.RecordWrapper(representation), record, judge) {
        val fields: List<ResolvedField> = representation.fields

        /** The effective position of [field]. Explicit unfinished input masks the fallback. */
        fun field(field: ResolvedField): Position = fieldBelow(field, field.effective(record.field(field.key)))

        /** Sparse records expose every field for editing, but only authored fields participate in a walk. */
        internal val participatingFields: Sequence<ResolvedField>
            get() =
                if (actual.named?.definition == StandardTypes.Patch.id) {
                    fields.asSequence().filter { record.field(it.key) != null }
                } else {
                    fields.asSequence()
                }

        override val children get() = participatingFields.map(::field)
    }

    /**
     * The [items] of a list or set whose type is a [representation]; [stored] is the kind the value was stored as,
     * which may differ from the kind the type declares.
     */
    class Items internal constructor(
        position: Position,
        val representation: SequenceResolvedRepresentation,
        val stored: CollectionKind,
        val items: List<ListItem>,
        payload: DataValue,
        judge: () -> Standing,
    ) : Branch(position, ResolvedRepresentation.SequenceWrapper(representation), payload, judge) {
        fun item(item: ListItem): Position = itemBelow(representation, item.id, item.value)

        override val children get() = items.asSequence().map(::item)
    }

    /** The [rows] of a map whose type is a [representation]. */
    class Mapping internal constructor(
        position: Position,
        val representation: MappingResolvedRepresentation,
        val rows: List<MapRow>,
        payload: DataValue,
        judge: () -> Standing,
    ) : Branch(position, ResolvedRepresentation.MappingWrapper(representation), payload, judge) {
        fun key(row: MapRow): Position = keyBelow(representation, row.id, row.key)

        fun value(row: MapRow): Position = valueBelow(representation, row.id, row.value)

        override val children get() = rows.asSequence().flatMap { sequenceOf(key(it), value(it)) }
    }

    /**
     * Nothing below can be read: the type that structures the value does not resolve ([shape] is null), the position
     * lies too deep, or the value does not have the form of its [shape].
     */
    class Opaque internal constructor(
        position: Position,
        shape: ResolvedRepresentation?,
        payload: DataValue,
        judge: () -> Standing,
    ) : Opened(position, shape, payload, judge)
}

/**
 * Opens [position]: the one place a type is matched against a stored value. The structure below follows the value's
 * own type when it stores one, else the declared type; the verdict judges that value against the declared type.
 */
fun CheckedCatalog.open(position: Position): Opened {
    if (position.tooDeep) return Opened.Opaque(position, null, position.value) { Standing.TooDeep }
    val value = position.value
    val expected = position.declared.expected
    if (value == DataValue.UNFILLED) return Opened.Unfilled(position, shapeOf(expected)) { Standing.Fits }
    if (value == DataValue.NULL) return Opened.Null(position, shapeOf(expected)) { nullStanding(position.declared) }
    val named = value as? DataValue.NamedWrapper
    val own = named?.actualType?.use ?: expected
    val judge = { standing(named, own, expected) }
    val shape = shapeOf(own) ?: return Opened.Opaque(position, null, value, judge)
    val payload = named?.payload ?: value
    if (payload == DataValue.UNFILLED) return Opened.Unfilled(position, shape, judge)
    return opened(position, shape, payload, named, own, judge) ?: Opened.Opaque(position, shape, payload, judge)
}

/** The node [payload] of a value of [own] type, [named] when it carries it, makes under [shape], or null when it does not have [shape]'s form. */
private fun CheckedCatalog.opened(
    position: Position,
    shape: ResolvedRepresentation,
    payload: DataValue,
    named: DataValue.NamedWrapper?,
    own: TypeUse,
    judge: () -> Standing,
): Opened? =
    when (shape) {
        is ResolvedRepresentation.ScalarWrapper -> {
            Opened.Scalar(position, shape, payload, shape.value.kind, named?.let { expand(own) }, judge)
        }

        is ResolvedRepresentation.LinkWrapper -> {
            (payload as? DataValue.LinkWrapper)?.let { Opened.Link(position, shape.value, it, judge) }
        }

        is ResolvedRepresentation.RecordWrapper -> {
            (payload as? DataValue.RecordWrapper)?.let { Opened.Record(position, shape.value, expand(own), it, judge) }
        }

        is ResolvedRepresentation.SequenceWrapper -> {
            items(position, shape.value, payload, judge)
        }

        is ResolvedRepresentation.MappingWrapper -> {
            (payload as? DataValue.MapValueWrapper)?.let { Opened.Mapping(position, shape.value, it.rows, it, judge) }
        }

        else -> {
            unknownVariant(shape)
        }
    }

/** The items of a list or set [payload] under a collection type, whichever kind it was stored as; null for any other form. */
private fun items(
    position: Position,
    representation: SequenceResolvedRepresentation,
    payload: DataValue,
    judge: () -> Standing,
): Opened.Items? =
    when (payload) {
        is DataValue.ListValueWrapper -> Opened.Items(position, representation, CollectionKind.LIST, payload.items, payload, judge)
        is DataValue.SetValueWrapper -> Opened.Items(position, representation, CollectionKind.SET, payload.items, payload, judge)
        else -> null
    }

/**
 * Where a formula gives a part of the value at [position] instead of the value itself, [position] among them. A Var
 * declared inside the value answers for its own parts, so those do not count.
 */
fun CheckedCatalog.computedParts(position: Position): List<ValueLocation> = buildList { addComputedParts(position, this) }

private fun CheckedCatalog.addComputedParts(
    position: Position,
    found: MutableList<ValueLocation>,
) {
    if (position.computed) {
        found += position.at
        return
    }
    val opened = open(position) as? Opened.Branch ?: return
    for (child in opened.children) {
        if (child.computed || child.declared.takesFormula) addComputedParts(child, found)
    }
}

/** How a stored value of [own] type, [named] when it carries that type, stands where [expected] is declared. */
private fun CheckedCatalog.standing(
    named: DataValue.NamedWrapper?,
    own: TypeUse,
    expected: TypeUse,
): Standing =
    when {
        named == null && expected is TypeUse.NamedWrapper -> Standing.Bare(EXPECTED_NAMED)
        named == null -> Standing.Fits
        expected is TypeUse.ScalarWrapper -> Standing.Foreign(WRONG_SCALAR)
        !isReadableAs(own, expected) -> Standing.Foreign(UNREADABLE_ACTUAL_TYPE)
        else -> Standing.Fits
    }

/** How a null stands where [declared] is declared. */
private fun nullStanding(declared: TypeUse): Standing =
    when {
        declared is TypeUse.NullableWrapper -> Standing.Fits
        declared.expected is TypeUse.ScalarWrapper -> Standing.Bare(WRONG_SCALAR)
        else -> Standing.Bare(EXPECTED_NAMED)
    }

/** The type a value at a position declared as this must have: the inner type of a nullable one, as it is stored. */
val TypeUse.expected: TypeUse get() = (if (this is TypeUse.NullableWrapper) value.value else this).storedUse

/** What a located value holds, or unfilled when nothing is stored there. */
private val LocatedPortableValue.storedValue: DataValue get() = (this as? LocatedPortableValue.Value)?.value ?: DataValue.UNFILLED

/** The representation of [use], read without resolving when it is a scalar. */
private fun CheckedCatalog.shapeOf(use: TypeUse): ResolvedRepresentation? =
    if (use is TypeUse.ScalarWrapper) {
        ResolvedRepresentation.createScalar(kind = use.value)
    } else {
        (resolve(use) as? Resolution.Ready)?.value?.schema?.representation
    }

/**
 * The position at [path] of this record on [owner], following [Opened.toward] from the root: a partial type starts at
 * one of its known fields. Null when no schema reaches the position or the path stops at a map row.
 */
fun AuthoringRecord.typedAt(
    owner: ResourceId,
    path: ValuePath,
    catalog: CheckedCatalog,
): Position? {
    var position = rootPosition(owner, path, catalog) ?: return null
    while (position.at.path.segments.size < path.segments.size) {
        position = catalog.open(position).toward(path) ?: return null
    }
    return position
}

/**
 * Where a read of this record on [owner] toward [path] starts: the whole record under a complete type, or the known
 * field [path] begins with. A field the creator's choices alone decide starts there, so a bind that reads it never asks
 * for the type it computes. Null when the type does not resolve or no known field starts [path].
 */
fun AuthoringRecord.rootPosition(
    owner: ResourceId,
    path: ValuePath,
    catalog: CheckedCatalog,
): Position? {
    val chosen = catalog.authoredTypeOf(configuration) as? Resolution.Ready
    (chosen?.value as? ResourceType.Partial)?.let { known -> fieldPosition(owner, path, known)?.let { return it } }
    val type = catalog.typeOf(owner, configuration) as? Resolution.Ready ?: return null
    return when (val resolved = type.value) {
        is ResourceType.Complete -> {
            val use = checkNotNull(resolved.checked.use.named)
            Position(use.use, DataValue.named(use, DataValue.RecordWrapper(payload)), ValueLocation.of(owner))
        }

        is ResourceType.Partial -> {
            fieldPosition(owner, path, resolved)
        }
    }
}

/** The field [path] begins with, or null when [type] does not know it. */
private fun AuthoringRecord.fieldPosition(
    owner: ResourceId,
    path: ValuePath,
    type: ResourceType.Partial,
): Position? {
    val name = (path.segments.firstOrNull() as? PathSegment.FieldWrapper)?.value?.name ?: return null
    val known = type.knownFields.singleOrNull { it.key == name } ?: return null
    return Position(known.type, known.effective(field(name)), ValueLocation.of(owner).field(name), depth = 1)
}

/**
 * The position of each field this record's type on [owner] knows: every field of a complete type, the known fields of a
 * partial one. Empty when the type does not resolve.
 */
fun AuthoringRecord.fieldPositions(
    owner: ResourceId,
    catalog: CheckedCatalog,
): List<Position> {
    val type = catalog.typeOf(owner, configuration) as? Resolution.Ready ?: return emptyList()
    val root = ValueLocation.of(owner)
    return type.value.knownFields.map { Position(it.type, it.effective(field(it.key)), root.field(it.key), depth = 1) }
}

/** The type a value at [path] of this record on [owner] has; null when no schema reaches it or the path stops at a map row. */
fun AuthoringRecord.authoredTypeAt(
    owner: ResourceId,
    path: ValuePath,
    catalog: CheckedCatalog,
): TypeUse? = typedAt(owner, path, catalog)?.actual

internal const val MAX_AUTHORED_VALUE_DEPTH = 512

private const val EXPECTED_NAMED = "expected_named"
private const val WRONG_SCALAR = "wrong_scalar"
private const val UNREADABLE_ACTUAL_TYPE = "unreadable_actual_type"

/** A missing key follows its declaration. Even unfinished input is a stored value. */
private fun ResolvedField.effective(stored: DataValue?): DataValue {
    val lower = fallback?.value ?: return stored ?: DataValue.UNFILLED
    return stored?.over(lower, 0) ?: lower
}

/** Only two records of the same applied type compose. Every other value replaces the lower value as a unit. */
private fun DataValue.over(
    lower: DataValue,
    depth: Int,
): DataValue {
    if (depth >= MAX_AUTHORED_VALUE_DEPTH || this !is DataValue.NamedWrapper || lower !is DataValue.NamedWrapper) return this
    if (actualType != lower.actualType) return this
    val current = payload as? DataValue.RecordWrapper ?: return this
    val base = lower.payload as? DataValue.RecordWrapper ?: return this
    val fields = base.value.fieldMap.toMutableMap()
    for (field in current.value.fields) {
        fields[field.name] = fields[field.name]?.let { field.value.over(it, depth + 1) } ?: field.value
    }
    return DataValue.named(actualType, DataValue.record(fields))
}

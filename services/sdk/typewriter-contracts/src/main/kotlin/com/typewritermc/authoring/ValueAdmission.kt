package com.typewritermc.authoring

import com.typewritermc.types.ResourceId
import com.typewritermc.types.actualType
import com.typewritermc.types.bits
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.catalog.Unavailability
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.catalog.referencedDefinitions
import com.typewritermc.types.catalog.unavailability
import com.typewritermc.types.endpoint
import com.typewritermc.types.field
import com.typewritermc.types.fields
import com.typewritermc.types.identityKey
import com.typewritermc.types.isCanonicalDecimal
import com.typewritermc.types.items
import com.typewritermc.types.named
import com.typewritermc.types.payload
import com.typewritermc.types.record
import com.typewritermc.types.rows
import com.typewritermc.types.signed
import com.typewritermc.types.unknownVariant
import com.typewritermc.types.use
import skirout.editor.v1.diagnostic.DeclarationDiagnostic
import skirout.editor.v1.diagnostic.StructuralResult
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FloatWidth
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.PartialSchema
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import java.math.BigInteger
import skirout.kernel.v1.resource_id.ResourceId as SkirResourceId

/** A value admitted against [schema] with no structural problems or unfinished locations. */
class CompleteValue internal constructor(
    val schema: CheckedType,
    val value: DataValue,
)

sealed interface CompletenessResult {
    data class Complete(
        val value: CompleteValue,
    ) : CompletenessResult

    data class Unfinished(
        val locations: List<ValueLocation>,
    ) : CompletenessResult

    data class Invalid(
        val problems: List<ValueProblem>,
    ) : CompletenessResult
}

/**
 * A way a value does not fit its schema, at the problem's location, and why. Two misfits are the same when their
 * location, code and cause agree, so a second use of a missing type is a new one.
 */
data class Misfit(
    val problem: ValueProblem,
    val cause: MisfitCause = MisfitCause.Shape,
) {
    /**
     * Whether a change made this misfit, given the ones the value had [before]. A link that does not fit and now points
     * at another target is new, as a new link would be; one that was removed is not, since that leaves less misfit.
     */
    fun isNewAgainst(before: Set<Misfit>): Boolean =
        this !in before && (cause is MisfitCause.Link || before.none { it.withoutLink() == this })

    private fun withoutLink(): Misfit = if (cause is MisfitCause.Link) copy(cause = MisfitCause.Shape) else this
}

/** Why a value does not fit; the problem's code says the same for clients. */
sealed interface MisfitCause {
    /** The value does not have the shape its schema asks for. */
    data object Shape : MisfitCause

    /** The value sits at a position its type does not declare, so no slot judges what it holds. */
    data object Undeclared : MisfitCause

    /** The link stored here, to [target], does not fit the slot its position declares. */
    data class Link(
        val target: SkirResourceId,
    ) : MisfitCause

    /** A type used here, [type], stands in as the error type for the reason [why]. */
    data class TypeUnavailable(
        val type: TypeDefinitionId,
        val why: Unavailability,
    ) : MisfitCause
}

/** The type this misfit is a use of when that type is unavailable, or null for any other misfit. */
val Misfit.unavailableType: TypeDefinitionId? get() = (cause as? MisfitCause.TypeUnavailable)?.type

/** Checks record shape and type compatibility while allowing [DataValue.UNFILLED] at otherwise valid locations. */
fun AuthoringRecord.validateStructure(
    owner: SkirResourceId,
    catalog: CheckedCatalog,
): StructuralResult {
    val problems = inspectStructure(owner, catalog).problems
    return if (problems.isEmpty()) StructuralResult.VALID else StructuralResult.InvalidWrapper(problems)
}

/**
 * Every structural problem of this record on [owner], with each use of a type that is gone or invalid inside its values
 * as its own misfit at its location: a named value's actual type or a stored type use.
 */
fun AuthoringRecord.structuralMisfits(
    owner: SkirResourceId,
    catalog: CheckedCatalog,
): List<Misfit> {
    val inspection = inspectStructure(owner, catalog)
    return inspection.misfits.map { misfit ->
        misfit.copy(problem = misfit.problem.copy(location = misfit.problem.location.copy(resource = owner)))
    }
}

private fun AuthoringRecord.inspectStructure(
    owner: SkirResourceId,
    catalog: CheckedCatalog,
): ValueInspection {
    val root = ValueLocation.of(AUTHORING_ROOT)
    val inspection = ValueInspection(allowOmission = true)
    val walk = ValueWalk(catalog, inspection)
    when (val type = catalog.typeOf(owner, configuration)) {
        is Resolution.Invalid -> {
            type.diagnostics.forEach { inspection.misfits += Misfit(it.asValueProblem(root)) }
        }

        is Resolution.Ready -> {
            when (val resolved = type.value) {
                is ResourceType.Complete -> walk.walkPayload(DataValue.RecordWrapper(payload), resolved.checked, root)
                is ResourceType.Partial -> inspectPartial(resolved.schema, walk, inspection, root)
            }
        }
    }
    return inspection
}

/** Admits a complete value for native use, distinguishing unfinished locations from structurally invalid content. */
fun CheckedType.complete(value: DataValue): CompletenessResult {
    val inspection = ValueInspection()
    val root = ValueLocation.of(AUTHORING_ROOT)
    var effective = value
    ValueWalk(resolver, inspection) { at, fallback ->
        val written = effective.writeField(at.path, fallback)
        if (written is ValueReplacement.Replaced) {
            effective = written.value
        } else {
            inspection.problem(at, "invalid_default_path")
        }
    }.walkChecked(value, this, root)
    return when {
        inspection.problems.isNotEmpty() -> CompletenessResult.Invalid(inspection.problems)
        inspection.unfinished.isNotEmpty() -> CompletenessResult.Unfinished(inspection.unfinished)
        else -> CompletenessResult.Complete(CompleteValue(this, effective))
    }
}

private fun AuthoringRecord.inspectPartial(
    partial: PartialSchema,
    walk: ValueWalk<Unit>,
    inspection: ValueInspection,
    root: ValueLocation,
) {
    val known = partial.knownFields.associateBy { it.key }
    val dependent = partial.dependentFields.associateBy { it.owner.name }
    val expectedKeys = known.keys + dependent.keys
    val problems = mutableListOf<Misfit>()
    val present = fields.mapView.keys
    (present - expectedKeys).forEach { key ->
        problems += Misfit(ValueProblem(location = root.field(key), code = UNDECLARED_FIELD), MisfitCause.Undeclared)
    }
    known.forEach { (name, field) ->
        val value = field(name) ?: return@forEach
        walk.walk(value, field.type, root.field(name))
    }
    dependent.forEach { (name, _) ->
        val value = field(name) ?: return@forEach
        if (value !=
            DataValue.UNFILLED
        ) {
            problems += Misfit(ValueProblem(location = root.field(name), code = "dependent_field_requires_type"))
        }
    }
    inspection.misfits += problems
}

/**
 * What the one schema walk does at each node it reaches. Inspection records a problem and goes on; evaluation stops at
 * the first. Every node sees a non null type: a nullable use around a value walks its inner type.
 */
interface ValueVisitor<R> {
    /** A check failed at [at] with [code], for the reason [cause]. */
    fun problem(
        at: ValueLocation,
        code: String,
        cause: MisfitCause = MisfitCause.Shape,
    )

    /** What a node that failed a check stands for, so inspection can go on. A visitor that throws in [problem] never reaches it. */
    fun placeholder(at: ValueLocation): R

    /** A draft can omit a required field. A complete value must supply it. */
    fun missing(at: ValueLocation) = problem(at, "missing_field")

    fun unfinished(at: ValueLocation): R

    fun nullValue(at: ValueLocation): R

    fun scalar(
        value: DataValue,
        kind: ScalarKind,
        at: ValueLocation,
    ): R

    fun link(
        link: DataValue.LinkWrapper,
        at: ValueLocation,
    ): R

    fun sequence(
        kind: CollectionKind,
        items: List<R>,
        at: ValueLocation,
    ): R

    fun mapping(
        rows: List<Pair<R, R>>,
        at: ValueLocation,
    ): R

    /** A named record; [actual] is the stored value's own type, expanded and applied, never a field key. */
    fun record(
        actual: TypeUse,
        fields: Map<String, R>,
        at: ValueLocation,
    ): R

    /** Any other named value, an enum case or a value class, with its payload's answer. */
    fun named(
        actual: TypeUse,
        payload: R,
        at: ValueLocation,
    ): R

    /** True for a Var or function typed position this visitor reads later; the walk then calls [deferred] and does not descend. */
    fun defers(use: TypeUse): Boolean = false

    fun deferred(
        value: DataValue,
        use: TypeUse,
        at: ValueLocation,
    ): R = error("This visitor reads every position now.")
}

/**
 * The one schema walk over a stored value, so fit, evaluation and the formula sites cannot drift apart: a post order
 * fold over [open]. Each position is opened, a value that does not fit its declared type is a problem the walk does not
 * go below, and the opened node is handed to [visitor] with its children's answers. The walk adds the checks between
 * siblings and of leaves: missing and undeclared fields, duplicate item ids, set values and map keys, the stored
 * collection kind, link endpoints, scalar forms and held types. A content type that is gone or invalid is a problem at
 * the named value or stored type use that names it.
 */
class ValueWalk<R>(
    private val catalog: CheckedCatalog,
    private val visitor: ValueVisitor<R>,
    private val onFallback: ((ValueLocation, DataValue) -> Unit)? = null,
) {
    /** [value] at the declared [use]. */
    fun walk(
        value: DataValue,
        use: TypeUse,
        at: ValueLocation,
    ): R = visit(Position(use, value, at))

    /** The payload [value] of [checked], such as a resource's fields under its configuration. */
    fun walkPayload(
        value: DataValue,
        checked: CheckedType,
        at: ValueLocation,
    ): R {
        val use = checkNotNull(checked.use.named) { "A payload belongs to a named type." }
        return contents(catalog.open(Position(checked.use, DataValue.named(use, value), at)))
    }

    /** [value] admitted against the applied [checked] type itself. */
    fun walkChecked(
        value: DataValue,
        checked: CheckedType,
        at: ValueLocation,
    ): R = visit(Position(checked.use, value, at))

    private fun visit(position: Position): R {
        if (!position.tooDeep) deferredUse(position)?.let { return visitor.deferred(position.value, it, position.at) }
        val opened = catalog.open(position)
        (opened.standing as? Standing.Unfit)?.let { return problem(position.at, it.code) }
        (position.value as? DataValue.NamedWrapper)?.let { noteUnavailable(it.actualType.use, position.at) }
        return contents(opened)
    }

    /** The use [visitor] defers at [position]: its declared use, or the use inside a nullable one holding a value. */
    private fun deferredUse(position: Position): TypeUse? {
        val declared = position.declared
        if (visitor.defers(declared)) return declared
        val value = position.value
        if (declared !is TypeUse.NullableWrapper || value == DataValue.UNFILLED || value == DataValue.NULL) return null
        return declared.value.value.takeIf(visitor::defers)
    }

    private fun contents(opened: Opened): R {
        val at = opened.position.at
        return when (opened) {
            is Opened.Unfilled -> {
                visitor.unfinished(at)
            }

            is Opened.Null -> {
                visitor.nullValue(at)
            }

            is Opened.Scalar -> {
                scalar(opened)
            }

            is Opened.Link -> {
                link(opened)
            }

            is Opened.Record -> {
                record(opened)
            }

            is Opened.Items -> {
                items(opened)
            }

            is Opened.Mapping -> {
                mapping(opened)
            }

            is Opened.Opaque -> {
                opaque(opened)
            }
        }
    }

    /** A scalar, answered as a named value when it is the payload of one. */
    private fun scalar(opened: Opened.Scalar): R {
        val at = opened.position.at
        val answer = scalar(opened.value, opened.kind, at)
        return opened.named?.let { visitor.named(it, answer, at) } ?: answer
    }

    private fun link(opened: Opened.Link): R {
        val at = opened.position.at
        if (opened.link.endpoint != opened.slot.endpoint) return problem(at, "wrong_endpoint")
        return visitor.link(opened.link, at)
    }

    private fun record(opened: Opened.Record): R {
        val at = opened.position.at
        val declared = opened.fields.mapTo(linkedSetOf()) { it.key }
        val present = opened.record.fields.mapView
        (present.keys - declared).forEach { name -> visitor.problem(at.field(name), UNDECLARED_FIELD, MisfitCause.Undeclared) }
        val answers =
            buildMap {
                for (field in opened.fields) {
                    if (field.key !in present) {
                        val fallback = field.fallback
                        if (fallback == null) {
                            visitor.missing(at.field(field.key))
                            continue
                        }
                        onFallback?.invoke(at.field(field.key), fallback.value)
                    }
                    put(field.key, visit(opened.field(field)))
                }
            }
        return visitor.record(opened.actual, answers, at)
    }

    private fun items(opened: Opened.Items): R {
        val at = opened.position.at
        val kind = opened.representation.kind
        if (opened.stored != kind) return problem(at, kind.expectedCode)
        val items = opened.items
        items
            .groupBy { it.id }
            .filterValues { it.size > 1 }
            .keys
            .forEach { id -> visitor.problem(at.item(id), "duplicate_item_id") }
        if (kind == CollectionKind.SET) {
            items.repeatsBy { it.value.identityKey() }.forEach { item -> visitor.problem(at.item(item.id), "duplicate_set_value") }
        }
        return visitor.sequence(kind, items.map { visit(opened.item(it)) }, at)
    }

    private fun mapping(opened: Opened.Mapping): R {
        val at = opened.position.at
        val rows = opened.rows
        rows
            .groupBy { it.id }
            .filterValues { it.size > 1 }
            .keys
            .forEach { id -> visitor.problem(at.item(id), "duplicate_item_id") }
        rows.repeatsBy { it.key.identityKey() }.forEach { row -> visitor.problem(at.item(row.id).mapKey(), "duplicate_map_key") }
        return visitor.mapping(rows.map { visit(opened.key(it)) to visit(opened.value(it)) }, at)
    }

    /** A value with nothing readable below: the form its type asks for, or why that type does not resolve. */
    private fun opaque(opened: Opened.Opaque): R {
        val at = opened.position.at
        val code =
            when (val shape = opened.shape) {
                null -> {
                    (catalog.resolve(opened.position.actual) as? Resolution.Invalid)?.diagnostics?.forEach { visitor.problem(at, it.code) }
                    return visitor.placeholder(at)
                }

                is ResolvedRepresentation.RecordWrapper -> {
                    "expected_record"
                }

                is ResolvedRepresentation.SequenceWrapper -> {
                    shape.value.kind.expectedCode
                }

                is ResolvedRepresentation.MappingWrapper -> {
                    "expected_map"
                }

                is ResolvedRepresentation.LinkWrapper -> {
                    "expected_link"
                }

                else -> {
                    unknownVariant(shape)
                }
            }
        return problem(at, code)
    }

    /** Reports each content type [use] names that stands in as the error type, at [at]. */
    private fun noteUnavailable(
        use: TypeUse,
        at: ValueLocation,
    ) {
        use.referencedDefinitions().distinct().filter { it.contentOwner() != null }.forEach { id ->
            catalog.unavailability(id)?.let { visitor.problem(at, it.code, MisfitCause.TypeUnavailable(id, it)) }
        }
    }

    private fun scalar(
        value: DataValue,
        kind: ScalarKind,
        at: ValueLocation,
    ): R {
        if (losesFloat32Precision(value, kind)) return problem(at, "float32_precision_loss")
        if (!scalarFits(value, kind)) return problem(at, "wrong_scalar")
        if (value is DataValue.TypeUseWrapper && !validateHeldType(value.value, at)) return visitor.placeholder(at)
        return visitor.scalar(value, kind, at)
    }

    /** A finite float stored at a 32 bit position that a Float cannot hold exactly. */
    private fun losesFloat32Precision(
        value: DataValue,
        kind: ScalarKind,
    ): Boolean =
        kind is ScalarKind.FloatWrapper &&
            kind.value.width == FloatWidth.THIRTY_TWO &&
            value is DataValue.FloatWrapper &&
            value.value.isFinite() &&
            value.value.toFloat().toDouble() != value.value

    /** Whether [value] has the form of a [kind] scalar. */
    private fun scalarFits(
        value: DataValue,
        kind: ScalarKind,
    ): Boolean =
        when (kind) {
            is ScalarKind.IntegerWrapper -> value is DataValue.IntegerWrapper && value.fits(kind.value.width)
            is ScalarKind.FloatWrapper -> value is DataValue.FloatWrapper && value.fits(kind.value.width)
            ScalarKind.DECIMAL -> value is DataValue.DecimalWrapper && value.value.isCanonicalDecimal()
            else -> plainScalarForms[kind]?.invoke(value) ?: unknownVariant(kind)
        }

    /** A held type must resolve; a content type it names that is gone or invalid is its own problem here. False when one was found. */
    private fun validateHeldType(
        use: TypeUse,
        at: ValueLocation,
    ): Boolean {
        var fits = true
        (catalog.resolve(use) as? Resolution.Invalid)?.let { invalid ->
            fits = false
            invalid.diagnostics.forEach { visitor.problem(at, it.code) }
        }
        use.referencedDefinitions().distinct().filter { it.contentOwner() != null }.forEach { id ->
            catalog.unavailability(id)?.let {
                fits = false
                visitor.problem(at, it.code, MisfitCause.TypeUnavailable(id, it))
            }
        }
        return fits
    }

    private fun problem(
        at: ValueLocation,
        code: String,
    ): R {
        visitor.problem(at, code)
        return visitor.placeholder(at)
    }
}

/** The code of a value stored where a collection of this kind is declared but not in that form. */
private val CollectionKind.expectedCode: String
    get() =
        when (this) {
            CollectionKind.LIST -> "expected_list"
            CollectionKind.SET -> "expected_set"
            else -> unknownVariant(this)
        }

/**
 * complete(), validateStructure and the misfits: the walk as a visitor that collects. A use of a type that is gone or
 * invalid is a misfit only misfits read; every other one is also a structural problem.
 */
private class ValueInspection(
    private val allowOmission: Boolean = false,
) : ValueVisitor<Unit> {
    override fun missing(at: ValueLocation) {
        if (!allowOmission) super.missing(at)
    }

    val misfits = mutableListOf<Misfit>()
    val unfinished = mutableListOf<ValueLocation>()

    val problems: List<ValueProblem> get() = misfits.filterNot { it.cause is MisfitCause.TypeUnavailable }.map { it.problem }

    override fun problem(
        at: ValueLocation,
        code: String,
        cause: MisfitCause,
    ) {
        misfits += Misfit(ValueProblem(location = at, code = code), cause)
    }

    override fun placeholder(at: ValueLocation) = Unit

    override fun unfinished(at: ValueLocation) {
        unfinished += at
    }

    override fun nullValue(at: ValueLocation) = Unit

    override fun scalar(
        value: DataValue,
        kind: ScalarKind,
        at: ValueLocation,
    ) = Unit

    override fun link(
        link: DataValue.LinkWrapper,
        at: ValueLocation,
    ) = Unit

    override fun sequence(
        kind: CollectionKind,
        items: List<Unit>,
        at: ValueLocation,
    ) = Unit

    override fun mapping(
        rows: List<Pair<Unit, Unit>>,
        at: ValueLocation,
    ) = Unit

    override fun record(
        actual: TypeUse,
        fields: Map<String, Unit>,
        at: ValueLocation,
    ) = Unit

    override fun named(
        actual: TypeUse,
        payload: Unit,
        at: ValueLocation,
    ) = Unit
}

private fun DataValue.IntegerWrapper.fits(width: IntegerWidth): Boolean = value.toBigIntegerOrNull()?.fits(width) == true

private fun DataValue.FloatWrapper.fits(width: FloatWidth): Boolean = value.isFinite() && value.fits(width)

private fun BigInteger.fits(width: IntegerWidth): Boolean {
    val bits = width.bits
    val minimum = if (width.signed) BigInteger.ONE.shiftLeft(bits - 1).negate() else BigInteger.ZERO
    val maximum =
        if (width.signed) {
            BigInteger.ONE.shiftLeft(bits - 1).subtract(BigInteger.ONE)
        } else {
            BigInteger.ONE.shiftLeft(bits).subtract(BigInteger.ONE)
        }
    return this in minimum..maximum
}

private fun Double.fits(width: FloatWidth): Boolean =
    when (width) {
        FloatWidth.THIRTY_TWO -> toFloat().isFinite() && toFloat().toDouble() == this
        FloatWidth.SIXTY_FOUR -> true
        else -> unknownVariant(width)
    }

private fun DeclarationDiagnostic.asValueProblem(at: ValueLocation) = ValueProblem(location = at, code = code)

private val AUTHORING_ROOT = ResourceId("authoring")

/** Every element after the first whose [key] an earlier element already has. */
private fun <T> List<T>.repeatsBy(key: (T) -> String): List<T> {
    val seen = hashSetOf<String>()
    return filterNot { seen.add(key(it)) }
}

/** The form of each scalar kind that has no width or canonical text to check. */
private val plainScalarForms: Map<ScalarKind, (DataValue) -> Boolean> =
    mapOf(
        ScalarKind.UNIT to { value -> value == DataValue.UNIT },
        ScalarKind.BOOLEAN to { value -> value is DataValue.BooleanWrapper },
        ScalarKind.TEXT to { value -> value is DataValue.StringValueWrapper },
        ScalarKind.BYTES to { value -> value is DataValue.BytesWrapper },
        ScalarKind.TIMESTAMP to { value -> value is DataValue.TimestampWrapper },
        ScalarKind.DURATION to { value -> value is DataValue.DurationWrapper },
        ScalarKind.TYPE to { value -> value is DataValue.TypeUseWrapper },
    )

/** The code of a value at a position its type does not declare. */
private const val UNDECLARED_FIELD = "unknown_field"

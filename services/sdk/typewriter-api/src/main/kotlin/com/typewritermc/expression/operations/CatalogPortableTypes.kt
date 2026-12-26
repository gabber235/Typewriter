package com.typewritermc.expression.operations

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.Opened
import com.typewritermc.authoring.Position
import com.typewritermc.authoring.Standing
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.of
import com.typewritermc.authoring.open
import com.typewritermc.types.actualType
import com.typewritermc.types.bigInteger
import com.typewritermc.types.bits
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.endpoint
import com.typewritermc.types.enumCases
import com.typewritermc.types.field
import com.typewritermc.types.fields
import com.typewritermc.types.isInstantiable
import com.typewritermc.types.signed
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FloatWidth
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import java.math.BigInteger

/**
 * The type facts of one checked catalog, as typed operations see them at evaluation time.
 *
 * A named value is an instance of a type its actual type is readable as: the type itself, a nominal ancestor, or a
 * compatible generic application. A structural value (one an operation computed without a nominal wrapper) is an
 * instance when its shape fits the type's resolved representation, item by item. Null is an instance only of
 * nullable types, and unfilled data is an instance of nothing.
 */
class CatalogPortableTypes(
    private val catalog: CheckedCatalog,
) : PortableTypes {
    override fun isInstance(
        value: DataValue,
        type: TypeUse,
    ): Boolean = fits(value, type, validatePayloads = false)

    /** The case names of the enum [type] in declaration order; empty when [type] is not an enum. */
    override fun enumCases(type: TypeUse): List<String> {
        val resolved = catalog.resolve(type) as? Resolution.Ready ?: return emptyList()
        return resolved.value.enumCases().orEmpty()
    }

    /**
     * Whether [value] is a complete instance of [type] whose every named payload the catalog admits for its actual
     * type, as content arriving from outside the evaluation must be.
     */
    override fun admits(
        value: DataValue,
        type: TypeUse,
    ): Boolean = fits(value, type, validatePayloads = true)

    private fun fits(
        value: DataValue,
        type: TypeUse,
        validatePayloads: Boolean,
    ): Boolean = fits(Position(type, value, ValueLocation.of(EVALUATED)), validatePayloads)

    /**
     * Whether the value at [position] is an instance of its declared type. A named value answers by its own type, a
     * structural one by the shape its position declares; a bare value is no misfit here, since operations compute
     * values without nominal wrappers.
     */
    private fun fits(
        position: Position,
        validatePayloads: Boolean,
    ): Boolean {
        val value = position.value
        if (value == DataValue.UNFILLED) return false
        val opened = catalog.open(position)
        return when {
            opened is Opened.Null -> opened.standing == Standing.Fits
            value is DataValue.NamedWrapper -> opened.standing == Standing.Fits && (!validatePayloads || completes(value))
            else -> fitsShape(opened, validatePayloads)
        }
    }

    /** Whether the named [value] is complete under its own type, as content arriving from outside the evaluation must be. */
    private fun completes(value: DataValue.NamedWrapper): Boolean {
        val resolved = catalog.resolve(value.actualType.use) as? Resolution.Ready ?: return false
        return resolved.value.complete(value) is CompletenessResult.Complete
    }

    /** A structural value against the shape its position declares, item by item. */
    private fun fitsShape(
        opened: Opened,
        validatePayloads: Boolean,
    ): Boolean =
        when (opened) {
            is Opened.Scalar -> {
                fitsScalar(opened.value, opened.kind)
            }

            is Opened.Items -> {
                opened.stored == opened.representation.kind && opened.children.all { fits(it, validatePayloads) }
            }

            is Opened.Mapping -> {
                opened.children.all { fits(it, validatePayloads) }
            }

            is Opened.Record -> {
                opened.shape?.isInstantiable() == true &&
                    opened.record.fields.size == opened.fields.size &&
                    opened.fields.all { field -> opened.record.field(field.key) != null && fits(opened.field(field), validatePayloads) }
            }

            is Opened.Link -> {
                opened.link.endpoint == opened.slot.endpoint
            }

            else -> {
                false
            }
        }
}

/** Whether a bare scalar has [kind], integers and floats within the kind's width. */
private fun fitsScalar(
    value: DataValue,
    kind: ScalarKind,
): Boolean =
    when (kind) {
        ScalarKind.UNIT -> {
            value == DataValue.UNIT
        }

        ScalarKind.BOOLEAN -> {
            value is DataValue.BooleanWrapper
        }

        ScalarKind.TEXT -> {
            value is DataValue.StringValueWrapper
        }

        ScalarKind.BYTES -> {
            value is DataValue.BytesWrapper
        }

        ScalarKind.DECIMAL -> {
            value is DataValue.DecimalWrapper
        }

        ScalarKind.TIMESTAMP -> {
            value is DataValue.TimestampWrapper
        }

        ScalarKind.DURATION -> {
            value is DataValue.DurationWrapper
        }

        ScalarKind.TYPE -> {
            value is DataValue.TypeUseWrapper
        }

        ScalarKind.VALUE_LOCATION -> {
            value is DataValue.ValueLocationWrapper
        }

        is ScalarKind.IntegerWrapper -> {
            value is DataValue.IntegerWrapper && value.bigInteger in integerRange(kind)
        }

        is ScalarKind.FloatWrapper -> {
            value is DataValue.FloatWrapper &&
                (kind.value.width != FloatWidth.THIRTY_TWO || value.value.toFloat().toDouble() == value.value)
        }

        else -> {
            false
        }
    }

private fun integerRange(kind: ScalarKind.IntegerWrapper): ClosedRange<BigInteger> {
    val width = kind.value.width
    return if (width.signed) {
        BigInteger.ONE.shiftLeft(width.bits - 1).negate()..BigInteger.ONE.shiftLeft(width.bits - 1) - BigInteger.ONE
    } else {
        BigInteger.ZERO..BigInteger.ONE.shiftLeft(width.bits) - BigInteger.ONE
    }
}

/** The resource an evaluated value is judged on: it belongs to none, so its positions differ only by path. */
private val EVALUATED = ResourceId(value = "evaluated")

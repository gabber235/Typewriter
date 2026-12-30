package com.typewritermc.types

import com.typewritermc.authoring.CompleteValue
import skirout.editor.v1.type_catalog.CanonicalValueHash
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.LinkValue
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValuePath
import java.security.MessageDigest

interface CanonicalValueEquality {
    fun equivalent(
        left: CompleteValue,
        right: CompleteValue,
    ): Boolean

    fun hash(value: CompleteValue): CanonicalValueHash
}

/**
 * Compares admitted values by concrete schema and representation, independently of editor collection identities.
 * Lists preserve order; sets and maps compare sorted representation keys. Repeated entries remain significant.
 */
object DefaultCanonicalValueEquality : CanonicalValueEquality {
    override fun equivalent(
        left: CompleteValue,
        right: CompleteValue,
    ): Boolean = left.schema.use == right.schema.use && left.value.canonicalValueKey() == right.value.canonicalValueKey()

    override fun hash(value: CompleteValue): CanonicalValueHash {
        val input = listOf(value.schema.use.semanticForm(), value.value.canonicalValueKey()).framed("value").encodeToByteArray()
        val digest = MessageDigest.getInstance("SHA256").digest(input)
        return CanonicalValueHash(value = digest.toHexString())
    }
}

/**
 * Returns the stable representation equality key for an authored value.
 *
 * This key ignores collection item and row identities. It does not certify that the value is complete or valid for
 * any schema.
 */
fun DataValue.canonicalValueKey(): String = key(withOpposites = true)

/**
 * Returns the key two authored values share when they are the same value: the [canonicalValueKey] with a link's
 * opposite left out, as `Ref` equality ignores it. The inlet of a link counts in both. Set values and map keys repeat when their identity keys match.
 */
fun DataValue.identityKey(): String = key(withOpposites = false)

private fun DataValue.key(withOpposites: Boolean): String =
    when (this) {
        DataValue.UNFILLED -> {
            "unfilled"
        }

        DataValue.NULL -> {
            "null"
        }

        is DataValue.RecordWrapper -> {
            fields
                .sortedBy { it.name }
                .map { field -> listOf(field.name, field.value.key(withOpposites)).framed("field") }
                .framed("record")
        }

        is DataValue.NamedWrapper -> {
            listOf(actualType.use.semanticForm(), payload.key(withOpposites)).framed("named")
        }

        is DataValue.ListValueWrapper -> {
            items.map { it.value.key(withOpposites) }.framed("list")
        }

        is DataValue.SetValueWrapper -> {
            items.map { it.value.key(withOpposites) }.sorted().framed("set")
        }

        is DataValue.MapValueWrapper -> {
            rows
                .map { listOf(it.key.key(withOpposites), it.value.key(withOpposites)).framed("row") }
                .sorted()
                .framed("map")
        }

        is DataValue.LinkWrapper -> {
            value.key(withOpposites)
        }

        is DataValue.TypeUseWrapper -> {
            listOf(value.semanticForm()).framed("type")
        }

        else -> {
            scalarKey()
        }
    }

private fun LinkValue.key(withOpposite: Boolean): String {
    val opposite = target.opposite?.takeIf { withOpposite }?.let(ValuePath.serializer::toJsonCode)
    return listOf(endpoint.value, target.resource.value, target.inlet?.value ?: "null", opposite ?: "null").framed("link")
}

private fun DataValue.scalarKey(): String =
    when (this) {
        DataValue.UNIT -> {
            "unit"
        }

        is DataValue.BooleanWrapper -> {
            "boolean:$value"
        }

        is DataValue.IntegerWrapper -> {
            "integer:$bigInteger"
        }

        is DataValue.FloatWrapper -> {
            "float:${value.toBits()}"
        }

        is DataValue.DecimalWrapper -> {
            "decimal:${value.toBigDecimal().stripTrailingZeros().toPlainString()}"
        }

        is DataValue.StringValueWrapper -> {
            "text:${value.length}:$value"
        }

        is DataValue.BytesWrapper -> {
            "bytes:${value.toByteArray().joinToString(",")}"
        }

        is DataValue.TimestampWrapper -> {
            "timestamp:$instant"
        }

        is DataValue.DurationWrapper -> {
            "duration:$duration"
        }

        is DataValue.ValueLocationWrapper -> {
            listOf(value.resource.value, ValuePath.serializer.toJsonCode(value.path)).framed("location")
        }

        else -> {
            unknownVariant(this)
        }
    }

private fun TypeUse.semanticForm(): String = canonicalText

private fun List<String>.framed(kind: String): String = "$kind:$size:" + joinToString("") { "${it.length}:$it" }

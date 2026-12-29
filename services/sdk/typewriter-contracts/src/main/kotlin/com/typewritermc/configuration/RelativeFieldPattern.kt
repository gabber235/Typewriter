package com.typewritermc.configuration

import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.enumCases
import com.typewritermc.types.unknownVariant
import skirout.editor.v1.catalog.RepresentationKind
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.FieldPatternSegment
import skirout.editor.v1.type_catalog.NamedFieldPatternSegment
import skirout.editor.v1.type_catalog.RelativeFieldPattern
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.ScalarKind

/** The pattern of the owning occurrence itself, with no segments. */
val RelativeFieldPattern.Companion.root: RelativeFieldPattern get() = ROOT_PATTERN

private val ROOT_PATTERN = RelativeFieldPattern(segments = emptyList())

/** A pattern of [segments] relative to the owning occurrence. */
fun RelativeFieldPattern.Companion.of(vararg segments: FieldPatternSegment): RelativeFieldPattern =
    RelativeFieldPattern(segments = segments.toList())

/** The segment that selects the record field [name]. */
fun FieldPatternSegment.Companion.field(name: String): FieldPatternSegment.FieldWrapper =
    FieldPatternSegment.FieldWrapper(NamedFieldPatternSegment(name = name))

/** The record field name this segment selects. */
val FieldPatternSegment.FieldWrapper.name: String get() = value.name

/** Checks the segments of a pattern read from outside the runtime: known segments and non blank field names. */
fun RelativeFieldPattern.requireValid(): RelativeFieldPattern =
    apply {
        segments.forEach { segment ->
            when (segment) {
                is FieldPatternSegment.FieldWrapper -> require(segment.name.isNotBlank()) { "Field pattern names must not be blank." }
                FieldPatternSegment.ITEMS, FieldPatternSegment.KEYS, FieldPatternSegment.VALUES -> Unit
                else -> throw IllegalArgumentException("Unknown field pattern segment.")
            }
        }
    }

/**
 * The representation kind of this type, where an enum is its own kind rather than a record, or null for a type value,
 * which has no portable representation and so matches no representation condition.
 */
fun CheckedType.representationKind(): RepresentationKind? =
    if (enumCases() !=
        null
    ) {
        RepresentationKind.ENUMERATION
    } else {
        schema.representation.kind()
    }

/**
 * The representation kind of this representation alone, or null for a type value, which has no portable
 * representation; a closed record of unit cases needs [representationKind].
 */
fun ResolvedRepresentation.kind(): RepresentationKind? =
    when (this) {
        is ResolvedRepresentation.ScalarWrapper -> {
            value.kind.representationKind()
        }

        is ResolvedRepresentation.RecordWrapper -> {
            RepresentationKind.RECORD
        }

        is ResolvedRepresentation.SequenceWrapper -> {
            when (val kind = value.kind) {
                CollectionKind.LIST -> RepresentationKind.LIST
                CollectionKind.SET -> RepresentationKind.SET
                else -> unknownVariant(kind)
            }
        }

        is ResolvedRepresentation.MappingWrapper -> {
            RepresentationKind.MAP
        }

        is ResolvedRepresentation.LinkWrapper -> {
            RepresentationKind.LINK
        }

        else -> {
            unknownVariant(this)
        }
    }

/** The representation kind of this scalar, or null for an address, which no configuration tells apart. */
fun ScalarKind.representationKind(): RepresentationKind? =
    when (this) {
        ScalarKind.VALUE_LOCATION -> null
        is ScalarKind.IntegerWrapper -> RepresentationKind.INTEGER
        is ScalarKind.FloatWrapper -> RepresentationKind.FLOAT
        else -> PLAIN_SCALAR_KINDS[this] ?: unknownVariant(this)
    }

/** The scalars without settings of their own. */
private val PLAIN_SCALAR_KINDS: Map<ScalarKind, RepresentationKind> =
    mapOf(
        ScalarKind.UNIT to RepresentationKind.UNIT,
        ScalarKind.BOOLEAN to RepresentationKind.BOOLEAN,
        ScalarKind.TEXT to RepresentationKind.TEXT,
        ScalarKind.BYTES to RepresentationKind.BYTES,
        ScalarKind.DECIMAL to RepresentationKind.DECIMAL,
        ScalarKind.TIMESTAMP to RepresentationKind.TIMESTAMP,
        ScalarKind.DURATION to RepresentationKind.DURATION,
        ScalarKind.TYPE to RepresentationKind.TYPE,
    )

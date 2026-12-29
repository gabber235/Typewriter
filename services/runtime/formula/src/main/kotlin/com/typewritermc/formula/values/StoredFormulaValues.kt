package com.typewritermc.formula.values

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.StoredReference
import com.typewritermc.types.bigInteger
import com.typewritermc.types.field
import com.typewritermc.types.items
import com.typewritermc.types.toResourceId
import com.typewritermc.types.unwrapNamed
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ListItem
import skirout.kernel.v1.resource_id.ResourceId

/*
 * Formula values as a source stores them. A formula is found by its stored type, not by the schema, so a formula under a
 * type that is gone is still read as a formula.
 */

/** The formula a stored Formula value holds, or null when it is not one. */
fun DataValue.storedFormula(): StoredFormula? {
    val record = unwrapNamed() as? DataValue.RecordWrapper ?: return null
    val source = (record.field("source") as? DataValue.StringValueWrapper)?.value ?: return null
    return StoredFormula(source, referenceItems(record).mapNotNull { it.value.storedReference() })
}

/** The reference a stored formula reference item holds, or null when it is not one. */
fun DataValue.storedReference(): StoredReference? {
    val reference = unwrapNamed() as? DataValue.RecordWrapper ?: return null
    val span = reference.field("at")?.unwrapNamed() as? DataValue.RecordWrapper ?: return null
    val start = (span.field("start") as? DataValue.IntegerWrapper)?.bigInteger?.toInt() ?: return null
    val end = (span.field("end") as? DataValue.IntegerWrapper)?.bigInteger?.toInt() ?: return null
    val output = (reference.field("output") as? DataValue.StringValueWrapper)?.value
    val key = (reference.field("key") as? DataValue.StringValueWrapper)?.value
    return StoredReference(TextSpan(start, end), reference.referenceTarget()?.toResourceId(), output, key)
}

/** The resource a stored formula reference points at, or null when a delete emptied it. */
fun DataValue.RecordWrapper.referenceTarget(): ResourceId? =
    (field("target")?.unwrapNamed() as? DataValue.LinkWrapper)?.value?.target?.resource

/** The reference items of a stored formula's record. */
private fun referenceItems(formula: DataValue.RecordWrapper): List<ListItem> =
    (formula.field("references")?.unwrapNamed() as? DataValue.ListValueWrapper)?.items.orEmpty()

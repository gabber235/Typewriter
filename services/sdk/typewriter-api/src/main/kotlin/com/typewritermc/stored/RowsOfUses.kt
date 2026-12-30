package com.typewritermc.stored

import com.typewritermc.identity.InstancePath
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldValue
import skirout.editor.v1.type_catalog.RecordPayload

/**
 * What the rows of a variable in a reusable book call the use they are of, beside its own keys. No creator can see or fill
 * it. A use has an id of its own, so nothing reads these rows any more once it is gone.
 */
const val OF_USE = "of use"

/** The key that a row for the copy at [path] has beside its own, or none for a variable in no reusable book. */
fun keysOfUse(path: InstancePath): Keys = if (path.segments.isEmpty()) emptyMap() else mapOf(OF_USE to KeyValue.Plain(path.asKey()))

/** The path of the copy of its variable that this row is of, which is empty for one in no reusable book. */
val Place.usePath: InstancePath get() = usePathOf((keys[OF_USE] as? KeyValue.Plain)?.value)

/** The path that the key [OF_USE] of a row holds as [key], which is empty without one. */
fun usePathOf(key: DataValue?): InstancePath {
    val steps = (key as? DataValue.RecordWrapper)?.value?.fields.orEmpty()
    return InstancePath(steps.map { (it.value as DataValue.StringValueWrapper).value })
}

/** Each step apart, because the length of one text in a key is limited. */
private fun InstancePath.asKey(): DataValue =
    DataValue.RecordWrapper(
        RecordPayload(
            fields =
                segments.mapIndexed { index, use ->
                    FieldValue(name = index.toString(), value = DataValue.StringValueWrapper(use))
                },
        ),
    )

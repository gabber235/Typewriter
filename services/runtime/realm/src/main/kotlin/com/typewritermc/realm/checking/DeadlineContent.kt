package com.typewritermc.realm.checking

import com.typewritermc.events.DeadlineSubscriberFields
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.formula.contentReadBy
import com.typewritermc.realm.formula.on
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** Every place in [resources], the content as saved, that says when the event [entry] runs: its deadline, and what that reads. */
context(reads: RealmReads)
internal fun contentOfDeadline(
    entry: ResourceId,
    resources: Map<ResourceId, AuthoringRecord>,
): Set<ValueLocation> {
    val deadline = DeadlineSubscriberFields.deadline.path.on(entry)
    val formulas = reads.read(FormulasOf(entry)).filter { it.holder == deadline }
    return formulas.flatMapTo(linkedSetOf(deadline)) { contentReadBy(it.at, resources) }
}

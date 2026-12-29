package com.typewritermc.realm.formula

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.realm.search.namesGoneResource
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** The warning that a saved search looks for something that is gone, since nothing else says why it finds too little. */
internal data class SavedSearchFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val stored = tracked().record(resource)?.field("filter")
        if (!stored.namesGoneResource()) return emptyList()
        return listOf(
            ContentFinding(
                "saved_search_target_gone",
                "This search looks for something that no longer exists. That part finds nothing.",
                ValueLocation(resource = resource, path = ValuePath.root.field("filter")),
                severity = DiagnosticSeverity.WARNING,
            ),
        )
    }
}

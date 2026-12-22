package com.typewritermc.realm.authoring

import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.types.unknownVariant
import skirout.editor.v1.authoring.AdmissionWindow
import skirout.editor.v1.authoring.AuthoringObservationId
import skirout.editor.v1.authoring.AuthoringResource
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.AuthoringState
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.checking.FindingSet
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The part of this view [scope] names, as editors receive it: its links as the graph judges them and, for the whole
 * state, the [findings] it reports judged against it alone. Both count their graph work on [work]. A submission made on
 * this state carries [window].
 */
internal fun AuthoringView.savedState(
    findings: () -> List<FindingSet>,
    scope: AuthoringScope,
    window: AdmissionWindow,
    work: GraphWork,
): AuthoringState =
    when (scope) {
        AuthoringScope.WHOLE -> {
            state(
                resources.keys,
                linkProjections(work),
                findings().forReply { it.judgedAgainst(this, work) },
                window,
            )
        }

        is AuthoringScope.ResourcesWrapper -> {
            val wanted = scope.value.toSet()
            state(wanted, linkProjections(work).filter { it.first in wanted || it.second in wanted }, emptyList(), window)
        }

        else -> {
            unknownVariant(scope)
        }
    }

private fun AuthoringView.state(
    wanted: Set<ResourceId>,
    links: List<LinkProjection>,
    findings: List<FindingSet>,
    window: AdmissionWindow,
): AuthoringState {
    val (present, absent) = wanted.sortedBy { it.value }.partition { it in resources }
    return AuthoringState(
        generation = catalog.generation,
        resources = present.map { AuthoringResource(id = it, content = resources.getValue(it)) },
        links = links,
        findings = findings,
        confirmedObservation = AuthoringObservationId(value = observationId),
        window = window,
        absent = absent,
    )
}

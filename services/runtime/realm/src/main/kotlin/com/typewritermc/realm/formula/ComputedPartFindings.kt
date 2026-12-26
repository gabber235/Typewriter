package com.typewritermc.realm.formula

import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.values.Evaluate
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.relations
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.ownsResources
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath

/**
 * One finding for each of [sites] whose value would say what holds what, such as the pages of a book. The realm reads
 * ownership from the links it stores, so a formula there would leave a resource without the owner a creator sees.
 */
context(reads: RealmReads)
internal fun computedOwnership(sites: List<FormulaSite>): List<ContentFinding> {
    val computed = sites.filterNot { it.body || it.changes }
    if (computed.isEmpty()) return emptyList()
    val owning = relations.filter { it.ownsResources }.flatMapTo(hashSetOf()) { listOf(it.first.id, it.second.id) }
    val catalog = valuesOf(reads).catalog
    return computed
        .filter { catalog.holdsLink(it.expected.result, owning, emptySet()) }
        .map { ContentFinding("formula_computed_owner", "What belongs to what is stored, not computed.", it.at) }
}

/** Whether every value of [use] has a place for a link at one of [endpoints]. The types [above] it are being looked at already. */
private fun CheckedCatalog.holdsLink(
    use: TypeUse,
    endpoints: Set<EndpointId>,
    above: Set<TypeUse>,
): Boolean {
    val held = if (use is TypeUse.NullableWrapper) use.value.value else use
    if (held !is TypeUse.NamedWrapper || held in above || above.size >= MAX_NESTED_TYPES) return false
    val inside = above + held
    return when (val shape = (resolve(held) as? Resolution.Ready)?.value?.schema?.representation) {
        is ResolvedRepresentation.LinkWrapper -> {
            shape.value.endpoint in endpoints
        }

        is ResolvedRepresentation.SequenceWrapper -> {
            holdsLink(shape.value.item, endpoints, inside)
        }

        is ResolvedRepresentation.MappingWrapper -> {
            holdsLink(shape.value.key, endpoints, inside) || holdsLink(shape.value.value, endpoints, inside)
        }

        is ResolvedRepresentation.RecordWrapper -> {
            shape.value.fields.any { holdsLink(it.type, endpoints, inside) }
        }

        else -> {
            false
        }
    }
}

private const val MAX_NESTED_TYPES = 64

/**
 * One finding for each formula of [sites] that gives a stored set or map an element or key it already has. Only what
 * the realm can evaluate itself is compared; the engine compares the rest when it reads the value.
 */
context(reads: RealmReads)
internal fun computedRepeats(sites: List<FormulaSite>): List<ContentFinding> =
    sites
        .flatMap { it.holder.collectionsAround() }
        .distinct()
        .mapNotNull { at ->
            val stored = reads.read(Evaluate(at)) as? Evaluation.Value ?: return@mapNotNull null
            val read = SourceEvaluationEnvironment(reads).complete(stored.value, at) as? Evaluation.Failed
            (read?.reason as? FormulaFailure.Duplicate)?.at
        }.distinct()
        .map { ContentFinding("formula_repeated_key", "This formula gives a value that is already here.", it) }

/** Every collection this location lies in, the outermost first. */
private fun ValueLocation.collectionsAround(): List<ValueLocation> =
    path.segments.indices
        .filter { path.segments[it] is PathSegment.ItemWrapper }
        .map { copy(path = ValuePath(segments = path.segments.take(it))) }

package com.typewritermc.authoring.edit

import com.typewritermc.authoring.ReadContext
import com.typewritermc.checking.InputIdentity
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.SelectionId
import skirout.kernel.v1.resource_id.ResourceId

/** What planning an edit asks of a catalog. */
interface PlanningCatalog {
    val generation: CatalogGeneration

    /** The code types plus what the resources of the view declare. */
    val checked: CheckedCatalog
    val nativeBindings: NativeBindingRegistry
    val relations: List<RelationContract>
}

/**
 * The saved state an edit is planned on: the realm's own view, or the part of it a client read. The planner and the
 * guards are the same on both. A client may know less than the realm, so nothing it plans is trusted: each fact it
 * relied on is a guard, and the realm compares every guard again when it admits the edit.
 */
interface AuthoringBaseline<Self : AuthoringBaseline<Self>> {
    val catalog: PlanningCatalog
    val resources: Map<ResourceId, AuthoringRecord>

    /** What edit expectations compare. */
    val facts: AuthoringFacts

    /** Ties what is read here to this one observation. */
    val readContext: ReadContext

    /** This state with the records of [upserts] replaced and [removed] gone, as the next staged write leaves it. */
    fun next(
        upserts: Map<ResourceId, AuthoringRecord>,
        removed: Set<ResourceId> = emptySet(),
    ): Self

    /** Runs [block] on the links of this state that project, counting on [work]. [block] may run twice. */
    fun <T> links(
        work: GraphWork,
        block: (LinkReader) -> T,
    ): T

    /** Runs [block] on fresh work, counted as the preparation of an edit. */
    fun <T> preparing(block: (GraphWork) -> T): T
}

/** The links at one resource that project. */
fun interface LinkReader {
    fun at(
        resource: ResourceId,
        endpoints: Collection<EndpointId>,
    ): List<LinkProjection>
}

/** What a finished edit would do to the state it was planned on. */
sealed interface Preview {
    data class Refused(
        val problems: List<ValueProblem>,
    ) : Preview

    data class Accepted(
        val plan: AuthoringMutationPlan,
    ) : Preview
}

/** Hears each fact a reader reads. */
interface ReadObserver {
    fun observe(identity: InputIdentity)

    /** Every fact heard so far in read order, or null when this observer keeps none. */
    val inputs: Set<InputIdentity>? get() = null
}

/** Keeps every fact it hears. */
open class KeptReads : ReadObserver {
    private val observed = linkedSetOf<InputIdentity>()

    override val inputs: Set<InputIdentity> get() = observed

    override fun observe(identity: InputIdentity) {
        observed += identity
    }
}

/** The fact that every resource was read, as a search over all of them does. */
val RESOURCE_SELECTION_INPUT: InputIdentity = InputIdentity.Selection(SelectionId(value = "realm.resources"))

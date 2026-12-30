package com.typewritermc.engine.overrides

import com.typewritermc.engine.audiences.AudienceParents
import com.typewritermc.engine.audiences.outsideParents
import com.typewritermc.engine.events.AppliesTo
import com.typewritermc.engine.events.EntriesOf
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.ThisEngine
import com.typewritermc.formula.execution.EngineOverrides
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.identity.Engine
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.Place
import com.typewritermc.types.toSkir
import skirout.kernel.v1.resource_id.ResourceId

/** The overrides this engine published, as [reads] finds them. Every formula an engine runs goes through here to read a variable. */
internal class OverridesHere(
    private val reads: QueryReads<ValueSource>,
) : EngineOverrides {
    override val engine: Engine get() = reads.read(ThisEngine)

    override fun on(variable: ResourceId): List<ResourceIdentity<*>> = reads.read(OverridesOn(variable))

    override fun on(
        variable: ResourceId,
        copy: InstancePath,
    ): List<ResourceIdentity<*>> = reads.read(OverridesOnCopy(variable, copy))

    override fun appliesTo(
        override: ResourceIdentity<*>,
        protagonist: Protagonist,
    ): Boolean = reads.read(AppliesTo(override, protagonist))

    override fun isUnderAudience(override: ResourceIdentity<*>): Boolean = override in reads.read(AudienceParents)

    override fun holds(
        override: ResourceIdentity<*>,
        player: Protagonist,
    ): Boolean = reads.read(InsideParents(override, player))

    override fun goesOn(
        override: ResourceIdentity<*>,
        place: Place,
    ): Boolean = reads.read(GoesOn(OverrideAt(override, place)))
}

/** Whether an override goes on, by itself so that another one that does changes nothing for its readers. */
private data class GoesOn(
    val at: OverrideAt,
) : Query<EngineState, Boolean> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Boolean = at in reads.read(OverridesGoingOn)
}

/** The overrides of every variable, each from the lowest priority to the highest and in one order when that is the same. */
private data object OverridesByVariable : Query<EngineState, Map<ResourceId, List<ResourceIdentity<*>>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<ResourceId, List<ResourceIdentity<*>>> =
        reads
            .read(EntriesOf(OverrideEntry::class, null))
            .sortedWith(
                compareBy({ it.priority }, { it.id.resource.value }, {
                    it.id.path.segments
                        .joinToString("/")
                }),
            ).groupBy({ (it.entry as OverrideEntry<*>).variable.target.toSkir() }, { it.id })
}

/** The overrides on [variable]. Its answer cuts off, so another override changes nothing for its readers. */
private data class OverridesOn(
    val variable: ResourceId,
) : Query<EngineState, List<ResourceIdentity<*>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): List<ResourceIdentity<*>> = reads.read(OverridesByVariable)[variable].orEmpty()
}

/** The overrides that can be about the [copy] of [variable], so one in another use changes nothing for its readers. */
private data class OverridesOnCopy(
    val variable: ResourceId,
    val copy: InstancePath,
) : Query<EngineState, List<ResourceIdentity<*>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): List<ResourceIdentity<*>> {
        val overrides = reads.read(OverridesOn(variable)).ifEmpty { return emptyList() }
        val copies = valuesOf(reads).copies ?: return overrides
        return overrides.filter { copies.follows(it.resource.toSkir(), it.path.segments, variable, copy.segments) }
    }
}

/** Whether [player] is inside an audience that [override] hangs under. */
private data class InsideParents(
    val override: ResourceIdentity<*>,
    val player: Protagonist,
) : Query<EngineState, Boolean> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Boolean = outsideParents(player, override) == null
}

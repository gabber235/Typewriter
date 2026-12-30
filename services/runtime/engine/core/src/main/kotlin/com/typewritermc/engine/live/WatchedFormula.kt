package com.typewritermc.engine.live

import com.typewritermc.authoring.BoundPath
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.FormulaReadException
import com.typewritermc.engine.values.MayBeSlow
import com.typewritermc.engine.values.PROTAGONIST
import com.typewritermc.engine.values.StoredAt
import com.typewritermc.engine.values.askedOf
import com.typewritermc.engine.values.isEmpty
import com.typewritermc.engine.values.valueAt
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.Var
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.live.Watched
import com.typewritermc.stored.Because
import skirout.editor.v1.type_catalog.TypeUse
import java.util.logging.Level
import java.util.logging.Logger

/** The watched formulas of one value type, each worked out for whom a handler watches it. */
internal class WatchedFormulas private constructor(
    private val shape: LiveShape<*>,
) : WorkedOut {
    override val name: String get() = "The watched formula ${shape.type}"
    override val declaration: String get() = shape.declaration

    override fun query(key: LiveKey<Live>): Query<EngineState, LiveAnswer<Live>> = WatchedFormula(key)

    companion object {
        fun of(shapes: List<LiveShape<*>>): List<WatchedFormulas> =
            shapes.filter { it.type.classifier == Watched::class }.map(::WatchedFormulas)
    }
}

/** What the formula at the key's place gives for its subject. One that fails for another reason than a missing value has none. */
private data class WatchedFormula(
    val key: LiveKey<Live>,
) : Query<EngineState, LiveAnswer<Live>>,
    MayBeSlow {
    @Suppress("UNCHECKED_CAST")
    private val at get() = key.keys.getValue("at") as BoundPath<out Var<Any?, *>>
    private val subject get() = key.identities.getValue("subject")

    context(reads: QueryReads<EngineState>)
    override fun compute(): LiveAnswer<Live> {
        val (declared, stored) = reads.read(StoredAt(at.location)) ?: return LiveAnswer.Absent(Because.Tracking)
        if (stored.isEmpty()) return LiveAnswer.Absent(Because.Tracking)
        val owner = "the entry $at"
        return try {
            if (declared != at.expected) throw FormulaReadException("The value of $owner is of another type than the handler watches.")
            LiveAnswer.Present(
                Watched(at, subject, valueAt(at.location, reads, owner, InstancePath(at.copy), askedOf(subject as? Protagonist, owner))),
            )
        } catch (failure: FormulaReadException) {
            val missing = failure.reason as? FormulaFailure.NoValue
            if (missing == null) log.log(Level.WARNING, "A watched formula has no value for $subject: ${failure.message}", failure)
            LiveAnswer.Absent(missing?.because ?: Because.Tracking)
        }
    }

    private companion object {
        val log: Logger = Logger.getLogger(WatchedFormulas::class.java.name)
    }
}

/** Whether the formula here is watched for [subject]: for each protagonist when it reads one, else once for the engine. */
internal fun BoundPath<*>.watchedFor(subject: Identity): Boolean {
    val signature = (expected as? TypeUse.NamedWrapper)?.value?.arguments?.lastOrNull() as? TypeUse.FunctionWrapper
    val reads = signature?.value?.context.orEmpty()
    return if (reads.any { it.name == PROTAGONIST }) subject is Protagonist else subject is Engine
}

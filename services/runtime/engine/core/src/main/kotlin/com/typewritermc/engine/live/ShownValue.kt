package com.typewritermc.engine.live

import com.typewritermc.authoring.append
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.engine.audiences.outsideParents
import com.typewritermc.engine.events.AppliesTo
import com.typewritermc.engine.events.EntriesOf
import com.typewritermc.engine.events.PublishedEntry
import com.typewritermc.engine.overrides.ShownEntry
import com.typewritermc.engine.overrides.ShownEntryFields
import com.typewritermc.engine.values.AppliedContent
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.EngineTime
import com.typewritermc.engine.values.FormulaReadException
import com.typewritermc.engine.values.MayBeSlow
import com.typewritermc.engine.values.askedOf
import com.typewritermc.engine.values.valueAt
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.execution.shownTo
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.isVar
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.game.EndsAtOnce
import com.typewritermc.game.GameValue
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.live.Shown
import com.typewritermc.live.ShownFields
import com.typewritermc.stored.Because
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toSkir
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import skirout.editor.v1.type_catalog.ValueLocation
import java.time.Clock
import java.time.Instant
import java.util.concurrent.ConcurrentHashMap
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.reflect.KClass
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.toJavaDuration

/** What one kind of thing makes a player see, worked out for each player an extension applies it to. */
internal class ShownValues private constructor(
    private val shape: LiveShape<*>,
) : WorkedOut {
    override val name: String get() = "What is shown as ${shape.type}"
    override val declaration: String get() = shape.declaration
    private val of = shape.shownKind

    init {
        require(of.isA(GameValue::class) || of.isA(ShownEntry::class)) { "Nothing can show ${of.simpleName} to a player." }
    }

    @Suppress("UNCHECKED_CAST")
    override fun query(key: LiveKey<Live>): Query<EngineState, LiveAnswer<Live>> {
        val player = key.owner as Protagonist
        return if (of.isA(ShownEntry::class)) {
            ShownOfEntries(player, of as KClass<out ShownEntry>)
        } else {
            ShownOfGame(player, of as KClass<out GameValue>)
        }
    }

    companion object {
        fun of(shapes: List<LiveShape<*>>): List<ShownValues> =
            shapes.filter { it.isShown }.distinctBy { it.declaration }.map(::ShownValues)
    }
}

private val LiveShape<*>.isShown: Boolean get() = type.classifier == Shown::class

/** What a shape of [Shown] shows. */
private val LiveShape<*>.shownKind: KClass<*> get() =
    type.arguments
        .first()
        .type
        ?.classifier as KClass<*>

private fun KClass<*>.isA(type: KClass<*>): Boolean = type.java.isAssignableFrom(java)

private val NOTHING_SHOWN = LiveAnswer.Absent(Because.Value)

private fun shown(
    player: Protagonist,
    value: Any,
): LiveAnswer<Live> = LiveAnswer.Present(Shown<Resource, Any>(player, value))

/** Why [player] is not shown [what], whose formula failed for [reason]. Only a value that is not there is no mistake. */
private fun failed(
    player: Protagonist,
    what: String?,
    reason: FormulaFailure?,
    failure: Exception,
): LiveAnswer<Live> {
    val missing = reason as? FormulaFailure.NoValue
    if (missing == null) log.log(Level.WARNING, "$player is not shown $what: ${failure.message ?: reason}", failure)
    return LiveAnswer.Absent(missing?.because ?: Because.Value)
}

private val log: Logger = Logger.getLogger(ShownValues::class.java.name)

/** What overrides make of the [value] of [player]. One whose formula fails shows nothing. */
private data class ShownOfGame(
    val player: Protagonist,
    val value: KClass<out GameValue>,
) : Query<EngineState, LiveAnswer<Live>>,
    MayBeSlow {
    context(reads: QueryReads<EngineState>)
    override fun compute(): LiveAnswer<Live> {
        val resource = reads.read(ResourceOf(value)) ?: return NOTHING_SHOWN
        return try {
            shownTo(player, resource.toSkir()) { reads.read(EngineTime) }?.let { shown(player, it) } ?: NOTHING_SHOWN
        } catch (failure: FailedEvaluation) {
            failed(player, value.simpleName, failure.reason, failure)
        }
    }
}

/** What the most important [entries] in force for [player] says. One whose formula fails shows nothing. */
private data class ShownOfEntries(
    val player: Protagonist,
    val entries: KClass<out ShownEntry>,
) : Query<EngineState, LiveAnswer<Live>>,
    MayBeSlow {
    context(reads: QueryReads<EngineState>)
    override fun compute(): LiveAnswer<Live> {
        val seen =
            reads
                .read(EntriesOf(entries, null))
                .sortedWith(
                    compareByDescending<PublishedEntry<*>> {
                        it.priority
                    }.thenByDescending { it.id.resource.value }.thenByDescending {
                        it.id.path.segments
                            .joinToString("/")
                    },
                ).firstOrNull { reads.read(InForce(it.id, player)) } ?: return NOTHING_SHOWN
        return try {
            shown(player, fieldsOf(seen.id))
        } catch (failure: FormulaReadException) {
            failed(player, seen.entry.name, failure.reason, failure)
        }
    }

    context(reads: QueryReads<EngineState>)
    private fun fieldsOf(entry: ResourceIdentity<*>): ShownFields {
        val at = ValueLocation.of(entry.resource.toSkir())
        val fields =
            checkNotNull(valuesOf(reads).resourceType(at.resource)) { "$entry has no type" }
                .schema.fields
                .filter { it.type.isVar() }
                .map { at.field(it.key).path }
        val owner = "the entry ${entry.resource.value}"
        return ShownFields(
            (fields - ShownEntryFields.during.path).associateWith {
                valueAt(at.append(it), reads, owner, entry.path, askedOf(player, owner))
            },
        )
    }
}

/** Whether [player] can be shown [entry] now. One whose During has no answer is not in force. */
private data class InForce(
    val entry: ResourceIdentity<*>,
    val player: Protagonist,
) : Query<EngineState, Boolean> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Boolean {
        if (!reads.read(AppliesTo(entry, player)) || outsideParents(player, entry) != null) return false
        val at = ValueLocation.of(entry.resource.toSkir()).append(ShownEntryFields.during.path)
        val owner = "the entry ${entry.resource.value}"
        return try {
            valueAt(at, reads, owner, entry.path, askedOf(player, owner)) == true
        } catch (_: FormulaReadException) {
            return false
        }
    }
}

/** The resource of the type [value]. Its answer cuts off, so another publication changes nothing for its readers. */
private data class ResourceOf(
    val value: KClass<out GameValue>,
) : Query<EngineState, ResourceId?> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): ResourceId? = reads.read(AppliedContent).gameValue(value)
}

/**
 * The shown values whose last override ended, which players keep seeing for half a second. Another override that starts
 * meanwhile takes over from there, so what the game itself says does not flash up in between. [again] looks at them once
 * more when that time is over.
 */
internal class ShownOn(
    shapes: List<LiveShape<*>>,
    private val clock: Clock,
    private val scope: CoroutineScope,
    private val again: () -> Unit,
) : AutoCloseable {
    private val shown =
        shapes
            .filter {
                it.isShown && !it.shownKind.java.isAnnotationPresent(EndsAtOnce::class.java)
            }.mapTo(hashSetOf()) { it.declaration }
    private val ending = ConcurrentHashMap<LiveKey<*>, Ending>()

    /** The values that still show. */
    val keys: List<LiveKey<*>> get() = ending.keys.toList()

    /** Whether [key], told as [before], still shows now that it is [now]. */
    fun shows(
        key: LiveKey<*>,
        before: LiveAnswer<Live>?,
        now: LiveAnswer<Live>,
    ): Boolean {
        val ended = key.declaration in shown && before is LiveAnswer.Present && now == LiveAnswer.Absent(Because.Value)
        if (ended && clock.instant() < ending.getOrPut(key) { Ending(clock.instant() + SHOWN_ON, timer()) }.until) return true
        ending.remove(key)?.timer?.cancel()
        return false
    }

    private fun timer(): Job =
        scope.launch {
            while (isActive) {
                // An idle timer: a player still seeing something is no work.
                @Suppress("ForbiddenMethodCall/engineWaits")
                delay(SHOWN_FOR)
                again()
            }
        }

    override fun close() = ending.values.forEach { it.timer.cancel() }

    private class Ending(
        val until: Instant,
        val timer: Job,
    )

    private companion object {
        val SHOWN_FOR = 500.milliseconds
        val SHOWN_ON: java.time.Duration = SHOWN_FOR.toJavaDuration()
    }
}

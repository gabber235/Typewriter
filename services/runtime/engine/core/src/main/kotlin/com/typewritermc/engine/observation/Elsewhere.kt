package com.typewritermc.engine.observation

import com.typewritermc.engine.events.EntriesOf
import com.typewritermc.engine.events.ServedKeys
import com.typewritermc.engine.live.LiveHere
import com.typewritermc.engine.live.Producers
import com.typewritermc.engine.live.candidates
import com.typewritermc.engine.live.keysOf
import com.typewritermc.engine.session.HoldsOf
import com.typewritermc.engine.values.ConnectedSince
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.HeldSubjects
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.RunStarted
import com.typewritermc.engine.values.ThisEngine
import com.typewritermc.engine.values.answerOf
import com.typewritermc.events.RuleAnswer
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.stored.Because
import java.time.Instant
import java.time.temporal.ChronoUnit

/** What the engines that hold a want's subjects say of it. */
internal sealed interface Elsewhere {
    /** None of the holders has a producer. */
    data object Nobody : Elsewhere

    /** No other engine holds the subjects. */
    data object Unheld : Elsewhere

    data object Unportable : Elsewhere

    /** Several engines produce it for the same subject and disagree. */
    data object Ambiguous : Elsewhere

    data class Told(
        val answer: RemoteAnswer,
    ) : Elsewhere
}

/**
 * What another engine says of [wanted] now. Only an engine that holds every subject counts, and only an answer made
 * under holds that are still current, so while a player moves there is no answer until the new engine gave one.
 */
internal data class ElsewhereOf(
    val wanted: Wanted,
) : Query<EngineState, Elsewhere> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Elsewhere {
        if (!reads.read(Reaches)) return Elsewhere.Nobody
        val holders = reads.read(RemoteHolds(wanted.subjects))
        if (holders.isEmpty()) return Elsewhere.Unheld
        val rows =
            when (val mirrors = reads.read(MirrorsOf(wanted))) {
                Mirrors.Unportable -> return Elsewhere.Unportable
                is Mirrors.Rows -> mirrors.rows.values
            }
        val answers =
            holders.map { (writer, claims) ->
                rows.firstOrNull { it.writer == writer && it.claims.areCurrent(claims) }
                    ?: throw NotLoaded("What the holder of ${wanted.subjects} says")
            }
        if (wanted is Wanted.One && !answers.about(wanted.key)) return Elsewhere.Unportable
        return agreed(answers)
    }

    context(reads: QueryReads<EngineState>)
    private fun List<RemoteAnswer>.about(key: LiveKey<*>): Boolean {
        val shape = reads.read(Producers).shape(key.declaration)
        return all { it.told !is Told.Present || shape?.keyOf(it.told.value) == key }
    }

    /** What the holders say together: one that has no producer leaves it to the others. */
    private fun agreed(answers: List<RemoteAnswer>): Elsewhere {
        val produced = answers.filter { it.told != Told.Unproduced }
        return when {
            produced.isEmpty() -> Elsewhere.Nobody
            produced.any { it.told == Told.Unportable } -> Elsewhere.Unportable
            produced.distinctBy { (it.told as? Told.Present)?.value ?: it.told }.size > 1 -> Elsewhere.Ambiguous
            else -> Elsewhere.Told(produced.minBy { it.writer.engine.value })
        }
    }

    override fun onCycle(members: Set<GraphKey<*>>): Elsewhere = Elsewhere.Nobody
}

/** A valid writer and a current claim do not prove the payload belongs to the requested key. */
@Suppress("UNCHECKED_CAST")
private fun LiveShape<*>.keyOf(value: Live): LiveKey<Live>? =
    if (type.classifier == value::class) (this as LiveShape<Live>).key(value) else null

/** An engine owns itself for its run. A player or session also needs a current claim from that run. */
internal data class RemoteHolds(
    val subjects: Set<Identity>,
) : Query<EngineState, Map<RowWriter, Map<Session, String>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<RowWriter, Map<Session, String>> {
        if (subjects.isEmpty()) return emptyMap()
        val engines = reads.read(RemoteEngines)
        val perSubject =
            subjects.map { subject ->
                if (subject is Engine) {
                    engines.values
                        .map { it.writer }
                        .filter { it.engine == subject.id }
                        .associateWith { emptyMap<Session, String>() }
                } else {
                    val holds = reads.read(HoldsOf(subject)).elsewhere
                    holds.entries
                        .mapNotNull { (session, hold) ->
                            val writer = engines[hold.activation]?.writer?.takeIf { it.engine == hold.holder }
                            writer?.let { it to (session to hold.claim) }
                        }.groupBy({ it.first }, { it.second })
                        .mapValues { it.value.toMap() }
                }
            }
        val everywhere = perSubject.map { it.keys }.reduce { some, others -> some intersect others }
        return everywhere.associateWith { run -> perSubject.fold(emptyMap()) { all, holds -> all + holds.getValue(run) } }
    }
}

/** A writer can have gained more sessions, but must still hold all those it named. */
internal fun Map<Session, String>.areCurrent(current: Map<Session, String>?): Boolean =
    current != null && isEmpty() == current.isEmpty() && all { (session, claim) -> current[session] == claim }

private val Wanted.subjects: Set<Identity>
    get() =
        when (this) {
            is Wanted.One -> key.identities.values.filterTo(linkedSetOf()) { it is Protagonist || it is Session || it is Engine }
            is Wanted.Events -> setOf(subject)
            is Wanted.Every -> emptySet()
        }

/** The live value of [key] as another engine produces it, or an untracked one when none does. */
internal data class LiveElsewhere<T : Live>(
    val key: LiveKey<T>,
) : Query<EngineState, LiveAnswer<T>> {
    @Suppress("UNCHECKED_CAST")
    context(reads: QueryReads<EngineState>)
    override fun compute(): LiveAnswer<T> {
        if (!reads.read(Reaches)) return LiveAnswer.Absent(Because.Tracking)
        val told = (reads.read(ElsewhereOf(Wanted.One(key))) as? Elsewhere.Told)?.answer?.told
        return when (told) {
            is Told.Present -> LiveAnswer.Present(told.value as T)
            Told.Absent -> LiveAnswer.Absent(Because.Value)
            else -> LiveAnswer.Absent(Because.Tracking)
        }
    }

    override fun onCycle(members: Set<GraphKey<*>>): LiveAnswer<T> = LiveAnswer.Absent(Because.Value)
}

/** This engine's own answer to a want, by the key it is about, null for what is no value of a query. */
internal data class OwnAnswer(
    val claims: Map<Session, String>,
    val connected: Instant,
    val told: Told,
)

/** What this engine has for one [query]: the values that hold, and whether each other one is known not to. */
internal data class HereOf<T : Live>(
    val query: LiveQuery<T>,
) : Query<EngineState, HereOf.Found<T>> {
    data class Found<T : Live>(
        val present: Map<LiveKey<T>, OwnAnswer>,
        val complete: Boolean,
    )

    context(reads: QueryReads<EngineState>)
    override fun compute(): Found<T> {
        val present = linkedMapOf<LiveKey<T>, OwnAnswer>()
        var complete = true
        keys().forEach { key ->
            when (val answer = answerOf { reads.read(OwnAnswerTo(key)) }) {
                RuleAnswer.Pending -> complete = false
                is RuleAnswer.Ready -> answer.value?.takeIf { it.told is Told.Present }?.let { present[key] = it }
            }
        }
        return Found(present, complete)
    }

    override fun onCycle(members: Set<GraphKey<*>>): Found<T> = Found(emptyMap(), complete = true)

    /** Each key [query] could mean here: every combination of whom and which entries this engine has for the open keys. */
    @Suppress("UNCHECKED_CAST")
    context(reads: QueryReads<EngineState>)
    private fun keys(): List<LiveKey<T>> {
        val shape = reads.read(Producers).shape(query.declaration)?.takeIf { it.canList(query) } ?: return emptyList()
        return shape.keysOf { input ->
            query.bound[input.name]?.let(::listOf) ?: input.candidates { reads.read(EntriesOf(it, null)).map { entry -> entry.id } }
        } as List<LiveKey<T>>
    }
}

/** What this engine itself says of [key], or null when it holds not everyone the key names. */
internal data class OwnAnswerTo(
    val key: LiveKey<*>,
) : Query<EngineState, OwnAnswer?> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): OwnAnswer? {
        val subjects = Wanted.One(key).subjects
        val here = reads.read(HeldSubjects) + reads.read(ThisEngine)
        if (!here.containsAll(subjects)) return null
        val hold = reads.read(OwnHold(subjects))
        val told =
            when (val answer = reads.read(LiveHere(key))) {
                null -> {
                    Told.Unproduced
                }

                is LiveAnswer.Absent -> {
                    Told.Absent
                }

                is LiveAnswer.Present -> {
                    Told.Present(
                        answer.value,
                        reads.read(Producers).since(key)?.let { reads.read(it).asSent() } ?: hold.since,
                    )
                }
            }
        return OwnAnswer(hold.claims, hold.connected, told)
    }
}

/** This engine's holds on [subjects], when the newest of them began and since when the owners' sessions run. */
internal data class OwnHold(
    val subjects: Set<Identity>,
) : Query<EngineState, OwnHold.Hold> {
    data class Hold(
        val claims: Map<Session, String>,
        val connected: Instant,
        val since: Instant,
    )

    context(reads: QueryReads<EngineState>)
    override fun compute(): Hold {
        val held = reads.read(ConnectedSince).filterKeys { it in subjects || it.protagonist in subjects }
        val started = reads.read(RunStarted)
        // Until its first write landed nobody else can check the hold, and since when the session runs is not known.
        if (held.values.any { it.since == null }) throw NotLoaded("Since when $subjects are connected")
        return Hold(
            held.mapValues { it.value.claim },
            (held.values.maxOfOrNull { it.connected } ?: started).asSent(),
            (held.values.mapNotNull { it.since }.maxOrNull() ?: started).asSent(),
        )
    }
}

/** This moment as the other engines get it, which is in milliseconds. A finer one here would order the same values differently. */
private fun Instant.asSent(): Instant = truncatedTo(ChronoUnit.MILLIS)

/**
 * Every value [query] names on all engines, those of this one worked out here. It has no answer until each engine that
 * produces the type told all it has. A player held by two engines during a move counts once, where they connected last.
 * The oldest comes first and equal ages keep one order on every engine, so a first few are the same everywhere.
 */
data class LiveAll<T : Live>(
    val query: LiveQuery<T>,
) : Query<EngineState, List<Mirrored<T>>> {
    @Suppress("UNCHECKED_CAST")
    context(reads: QueryReads<EngineState>)
    override fun compute(): List<Mirrored<T>> {
        val shape = reads.read(Producers).shape(query.declaration) as LiveShape<Live>? ?: return emptyList()
        val here = reads.read(ThisEngine).id
        val found = reads.read(HereOf(query))
        if (!found.complete) throw NotLoaded("Every value of $query here")
        val newest = LinkedHashMap<LiveKey<*>, Dated<T>>()
        found.present.forEach { (key, answer) -> newest[key] = Dated(answer.mirroredBy(here), answer.connected) }
        if (shape.aboutSomebody) {
            remote(shape).forEach { (key, row) ->
                val present = row.told as Told.Present
                val mirrored = Mirrored(present.value as T, row.writer.engine, present.since)
                newest.merge(key, Dated(mirrored, row.connected), ::later)
            }
        }
        return newest.entries.sortedWith(compareBy({ it.value.mirrored.since }, { it.key.toString() })).map { it.value.mirrored }
    }

    /** A value worked out from every value of its own type has none, so there are none to read. */
    override fun onCycle(members: Set<GraphKey<*>>): List<Mirrored<T>> = emptyList()

    context(reads: QueryReads<EngineState>)
    private fun remote(shape: LiveShape<Live>): List<Pair<LiveKey<Live>, RemoteAnswer>> {
        if (!reads.read(Reaches)) return emptyList()
        val engines = reads.read(RemoteEngines)
        val producing = engines.values.filter { query.declaration in it.values }.map { it.writer }
        if (producing.isEmpty()) return emptyList()
        val rows =
            when (val mirrors = reads.read(MirrorsOf(Wanted.Every(query)))) {
                Mirrors.Unportable -> return emptyList()
                is Mirrors.Rows -> mirrors.rows.values.filter { it.writer in producing }
            }
        val complete = rows.filter { it.told == Told.Complete }.map { it.writer }
        if (!complete.containsAll(producing)) throw NotLoaded("Every value of $query elsewhere")
        // Demand every needed session follow in one pass, even while the first is still loading.
        var pending = false
        val accepted =
            rows.mapNotNull { row ->
                val value = (row.told as? Told.Present)?.value ?: return@mapNotNull null
                val key = shape.keyOf(value) ?: return@mapNotNull null
                if (!key.identities.entries.containsAll(query.bound.entries)) return@mapNotNull null
                val holds = RemoteHolds(Wanted.One(key).subjects)
                when (val current = answerOf { reads.read(holds) }) {
                    RuleAnswer.Pending -> {
                        pending = true
                        null
                    }

                    is RuleAnswer.Ready -> {
                        (key to row).takeIf { row.claims.areCurrent(current.value[row.writer]) }
                    }
                }
            }
        if (pending) throw NotLoaded("The holders of $query")
        return accepted
    }

    @Suppress("UNCHECKED_CAST")
    private fun OwnAnswer.mirroredBy(engine: EngineId): Mirrored<T> =
        (told as Told.Present).let { Mirrored(it.value as T, engine, it.since) }

    private fun later(
        one: Dated<T>,
        other: Dated<T>,
    ): Dated<T> = maxOf(one, other, compareBy({ it.connected }, { it.mirrored.producer.value }))

    private class Dated<T : Live>(
        val mirrored: Mirrored<T>,
        val connected: Instant,
    )
}

/** This engine's rows for everything other engines want that it can say something of. */
internal data object OwnAnswers : Query<EngineState, Map<Wanted, OwnAnswers.Answer>> {
    /** Either [whole], the one row that answers the want, or the values of a query, [complete] once all are known. */
    data class Answer(
        val whole: OwnAnswer? = null,
        val values: Map<LiveKey<*>, OwnAnswer> = emptyMap(),
        val complete: Boolean = false,
    )

    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<Wanted, Answer> =
        reads
            .read(RemoteInterests)
            .keys
            .mapNotNull { wanted -> (answerOf { reads.read(AnswerTo(wanted)) } as? RuleAnswer.Ready)?.value?.let { wanted to it } }
            .toMap()
}

private data class AnswerTo(
    val wanted: Wanted,
) : Query<EngineState, OwnAnswers.Answer?> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): OwnAnswers.Answer? =
        when (wanted) {
            is Wanted.One -> {
                reads.read(OwnAnswerTo(wanted.key))?.let { OwnAnswers.Answer(whole = it) }
            }

            is Wanted.Every -> {
                if (!reads.read(Producers).produces(wanted.query.declaration)) return null
                val found = reads.read(HereOf(wanted.query))
                OwnAnswers.Answer(values = found.present.mapKeys { (key, _) -> key }, complete = found.complete)
            }

            is Wanted.Events -> {
                if (wanted.subject !in reads.read(HeldSubjects) + reads.read(ThisEngine)) return null
                val hold = reads.read(OwnHold(setOf(wanted.subject)))
                val watches = reads.read(RemoteInterests)[wanted].orEmpty().flatMapTo(linkedSetOf()) { it.watches }
                val serves =
                    reads.read(SharedHere)[wanted.event].orEmpty().any { source ->
                        reads.read(source).any { it.subject == null || it.subject == wanted.subject }
                    }
                val told = if (serves) Told.Following(watches) else Told.Unproduced
                OwnAnswers.Answer(whole = OwnAnswer(hold.claims, hold.connected, told))
            }
        }
}

/** The shared events this engine has a source of. */
internal data object SharedHere : InputKey<EngineState, Map<String, List<ServedKeys>>> {
    override fun read(environment: EngineState): Map<String, List<ServedKeys>> = environment.remote?.shared.orEmpty()
}

package com.typewritermc.engine.observation

import com.typewritermc.events.Event
import com.typewritermc.events.Origin
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.live.Live
import com.typewritermc.live.LiveKey
import com.typewritermc.stored.Because
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import skirout.editor.v1.watch.ContentReport
import kotlin.reflect.KClass

/**
 * What engine code outside a rule observes of any engine of the realm. A watch asks for something until it closes, and
 * all watches of an engine for the same thing ask once. It checks engines only: whoever shows a watch to a user decides
 * whether that user may see it.
 */
interface Observations {
    fun <T : Live> watch(key: LiveKey<T>): Watch<Observation<Mirrored<T>>>

    /** Every value [query] names on every engine, the oldest first. */
    fun <T : Live> watch(query: LiveQuery<T>): Watch<Observation<List<Mirrored<T>>>>

    /**
     * Each allowed occurrence of the shared event [event] about [subject] on the other engine that has [subject], from
     * when the watch reached its source there. A source of this engine itself is not observed: its rules hear that. The
     * watch goes on when [subject] moves to another engine.
     */
    fun <E : Event> watchElsewhere(
        event: KClass<E>,
        subject: Identity,
    ): EventWatch<E>

    /** Every engine of the realm that runs now, and how far each is with the selected publication. */
    val engines: StateFlow<Map<EngineId, ContentReport>>
}

interface Watch<out S> : AutoCloseable {
    val state: StateFlow<S>
}

/** What a watch knows now. */
sealed interface Observation<out V> {
    /** Nothing is known yet, also while a player moves and their new engine did not answer. */
    data object Loading : Observation<Nothing>

    data class Present<out V>(
        val value: V,
    ) : Observation<V>

    /** Its producer says there is no value. */
    data class Absent(
        val because: Because,
    ) : Observation<Nothing>

    data class Unavailable(
        val reason: Reason,
    ) : Observation<Nothing>

    enum class Reason {
        /** Nobody holds the subject, or whoever does has nothing that produces it. */
        NO_PRODUCER,

        /** No other engine holds the subject of a watched event now, also while they are between two engines. */
        NOT_HELD,

        /** It names or holds something with no form outside its engine. */
        NOT_PORTABLE,

        /** Several engines answer for the subject and disagree. */
        AMBIGUOUS,

        /** This engine cannot reach the others now. */
        DISCONNECTED,
    }
}

/**
 * The occurrences of one event about one subject. [state] is present once the source there now confirmed this very
 * watch, and only then does it follow. The source marks each occurrence with the watches open when it was raised, so
 * none reaches a watch opened later. Once [close] returned, [occurrences] gives none, also none that waited.
 */
interface EventWatch<out E : Event> : AutoCloseable {
    val id: String
    val state: StateFlow<Observation<Unit>>

    /** For one collector. When it falls too far behind, new occurrences are dropped and counted. */
    val occurrences: Flow<Observed<E>>
}

/** One occurrence on the engine [source]. Two equal events are two occurrences. */
data class Observed<out E : Event>(
    val occurrence: String,
    val event: E,
    /** Who caused it, when that is a connection the source holds itself: it can vouch for no other. */
    val origin: Origin?,
    val source: EngineId,
)

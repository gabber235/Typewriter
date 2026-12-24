package com.typewritermc.engine.observation

import com.typewritermc.engine.delivery.toSession
import com.typewritermc.engine.delivery.toWire
import com.typewritermc.events.Event
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import com.typewritermc.live.LiveKey
import com.typewritermc.protocol.transport.generated.ObservationsBucket
import com.typewritermc.services.libs.communicator.kv.KeyValueBuckets
import com.typewritermc.services.libs.communicator.kv.LeaseCodec
import com.typewritermc.services.libs.communicator.kv.LeaseEntry
import com.typewritermc.services.libs.communicator.kv.LeaseState
import com.typewritermc.services.libs.communicator.kv.LeaseStore
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.flow.StateFlow
import okio.ByteString.Companion.encodeUtf8
import okio.ByteString.Companion.toByteString
import skirout.editor.v1.event.ClaimedSession
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.PublicationId
import skirout.editor.v1.watch.InterestRow
import skirout.editor.v1.watch.MirrorRow
import skirout.editor.v1.watch.MirroredAnswer
import skirout.editor.v1.watch.ObservationEntry
import skirout.editor.v1.watch.ObservationRow
import skirout.editor.v1.watch.PresentValue
import skirout.editor.v1.watch.ProducerRow
import skirout.editor.v1.watch.Watched
import skirout.editor.v1.watch.WatchedEvent
import skirout.editor.v1.watch.WatchedKey
import skirout.editor.v1.watch.WatchedValue
import java.io.IOException
import java.util.logging.Logger
import skirout.editor.v1.watch.ContentReport as WireReport
import skirout.kernel.v1.session_id.EngineId as WireEngineId

/** The kinds of rows in the observations bucket, the first token of each key. */
internal enum class RowKind(
    val token: String,
) {
    PRODUCER("producer"),
    INTEREST("interest"),
    MIRROR("mirror"),
}

/**
 * The key of one row, `<kind>.<topic>.<item>.<service>.<run>`. The broker lets a service write only under its own token.
 * Every run of an engine has keys of its own, so a late write of an earlier run never touches a row of the next.
 */
internal data class RowKey(
    val kind: RowKind,
    val topic: String,
    val item: String,
    val service: String,
    val run: String,
) {
    val text: String get() = "${kind.token}.$topic.$item.$service.$run"

    companion object {
        /** The topic or item of a row that needs none. */
        const val NONE = "_"

        /** The item of the row that ends the first values of a query. */
        const val COMPLETE = "complete"

        fun parse(text: String): RowKey? {
            val tokens = text.split('.')
            val kind = RowKind.entries.firstOrNull { it.token == tokens.first() }
            return if (tokens.size == 5 && kind != null) RowKey(kind, tokens[1], tokens[2], tokens[3], tokens[4]) else null
        }

        fun every(kind: RowKind): String = "${kind.token}.*.*.*.*"

        fun mirrorsOf(topic: String): String = "${RowKind.MIRROR.token}.$topic.*.*.*"
    }
}

/** [value] as one key token that no two values share. */
internal fun tokenOf(value: String): String =
    value
        .encodeUtf8()
        .sha256()
        .hex()
        .take(32)

/** What a row holds, or nothing once its engine took it back. */
internal data class RowBody(
    val row: ObservationRow?,
)

/** The observations bucket of [realm]. */
internal fun observationStore(
    buckets: StateFlow<KeyValueBuckets?>,
    realm: String,
): LeaseStore<EngineId, RowBody> = LeaseStore(buckets, ObservationsBucket.name(realm), RowLeaseCodec)

internal object RowLeaseCodec : LeaseCodec<EngineId, RowBody> {
    private val log: Logger = Logger.getLogger(RowLeaseCodec::class.java.name)

    override fun encode(entry: LeaseEntry<EngineId, RowBody>): ByteArray {
        val wire =
            when (val state = entry.state) {
                is LeaseState.Held -> {
                    ObservationEntry(
                        engine = WireEngineId(value = state.holder.value),
                        activation = state.activation,
                        claimed = state.claimed,
                        claim = state.claim,
                        row = entry.value.row,
                    )
                }

                is LeaseState.Vacant -> {
                    ObservationEntry(
                        engine = WireEngineId(value = state.last.value),
                        activation = "",
                        claimed = java.time.Instant.EPOCH,
                        claim = "",
                        row = null,
                    )
                }
            }
        return ObservationEntry.serializer.toBytes(wire).toByteArray()
    }

    override fun decode(bytes: ByteArray): LeaseEntry<EngineId, RowBody>? =
        try {
            val wire = ObservationEntry.serializer.fromBytes(bytes.toByteString())
            val engine = EngineId(wire.engine.value)
            val state =
                if (wire.row == null) LeaseState.Vacant(engine) else LeaseState.Held(engine, wire.claimed, wire.activation, wire.claim)
            LeaseEntry(state, RowBody(wire.row))
        } catch (failure: IllegalArgumentException) {
            unreadable(failure)
        } catch (failure: IOException) {
            unreadable(failure)
        }

    private fun unreadable(failure: Exception): Nothing? {
        log.warning("Skipped an observation row no engine can read: $failure")
        return null
    }
}

/** Turns wants and answers into rows and back, with the deployment's own record bindings. */
internal class ObservationCodec(
    private val values: StoredCodec,
) {
    /** [wanted] for other engines, or null when it names something that has no form outside this one. */
    fun watched(wanted: Wanted): Watched? =
        when (wanted) {
            is Wanted.One -> {
                val key = wanted.key
                if (key.identities.size < key.keys.size) null else value(key.declaration, key.identities)?.let(Watched::ValueWrapper)
            }

            is Wanted.Every -> {
                value(wanted.query.declaration, wanted.query.bound)?.let(Watched::ValuesWrapper)
            }

            is Wanted.Events -> {
                portable { values.encode(wanted.subject) }?.let { Watched.EventsWrapper(WatchedEvent(event = wanted.event, subject = it)) }
            }
        }

    private fun value(
        declaration: String,
        keys: Map<String, Identity>,
    ): WatchedValue? =
        portable {
            WatchedValue(
                declaration = declaration,
                keys = keys.toSortedMap().map { (role, identity) -> WatchedKey(role = role, identity = values.encode(identity)) },
            )
        }

    /** What [watched] asks this engine for, or null when it does not know the types it names or a key comes twice. */
    fun wanted(watched: Watched): Wanted? =
        portable {
            when (watched) {
                is Watched.ValueWrapper -> {
                    Wanted.One(
                        LiveKey<com.typewritermc.live.Live>(watched.value.declaration, watched.value.identities()),
                    )
                }

                is Watched.ValuesWrapper -> {
                    Wanted.Every(
                        LiveQuery<com.typewritermc.live.Live>(watched.value.declaration, watched.value.identities()),
                    )
                }

                is Watched.EventsWrapper -> {
                    events(watched.value)
                }

                else -> {
                    null
                }
            }
        }

    fun events(watched: WatchedEvent): Wanted.Events = Wanted.Events(watched.event, values.identity(watched.subject))

    private fun WatchedValue.identities(): Map<String, Identity> {
        require(keys.distinctBy { it.role }.size == keys.size) { "A key of $declaration comes twice" }
        return keys.associate { it.role to values.identity(it.identity) }
    }

    fun topic(watched: Watched): String = tokenOf(Watched.serializer.toJsonCode(watched))

    /** The key token of one value of a query. It only keeps rows apart: a reader takes the key from the value. */
    fun item(key: LiveKey<*>): String = tokenOf(DataValueKeys.of(key, values))

    fun interest(
        watched: Watched,
        watches: Set<String>,
    ): ObservationRow = ObservationRow.InterestWrapper(InterestRow(watched = watched, watches = watches.sorted()))

    fun producer(
        produces: Set<String>,
        shares: Set<String>,
        content: ContentReport,
    ): ObservationRow =
        ObservationRow.ProducerWrapper(ProducerRow(values = produces.sorted(), events = shares.sorted(), content = content.toWire()))

    fun mirror(answer: OwnAnswer): ObservationRow {
        val told =
            when (val told = answer.told) {
                is Told.Present -> {
                    portable { values.encode(told.value) }
                        ?.let { MirroredAnswer.PresentWrapper(PresentValue(value = it, since = told.since)) }
                        ?: MirroredAnswer.UNPORTABLE
                }

                Told.Absent -> {
                    MirroredAnswer.ABSENT
                }

                Told.Unproduced -> {
                    MirroredAnswer.UNPRODUCED
                }

                Told.Unportable -> {
                    MirroredAnswer.UNPORTABLE
                }

                Told.Complete -> {
                    MirroredAnswer.COMPLETE
                }

                is Told.Following -> {
                    MirroredAnswer.FollowingWrapper(told.watches.sorted())
                }
            }
        return ObservationRow.MirrorWrapper(MirrorRow(claims = answer.claims.toWire(), connected = answer.connected, answer = told))
    }

    fun answer(
        writer: RowWriter,
        row: MirrorRow,
    ): RemoteAnswer? {
        val told =
            when (val answer = row.answer) {
                // A value this deployment has no type for is as unreadable here as one without a form.
                is MirroredAnswer.PresentWrapper -> {
                    portable { Told.Present(values.live(answer.value.value), answer.value.since) }
                        ?: Told.Unportable
                }

                MirroredAnswer.ABSENT -> {
                    Told.Absent
                }

                MirroredAnswer.UNPRODUCED -> {
                    Told.Unproduced
                }

                MirroredAnswer.UNPORTABLE -> {
                    Told.Unportable
                }

                MirroredAnswer.COMPLETE -> {
                    Told.Complete
                }

                is MirroredAnswer.FollowingWrapper -> {
                    Told.Following(answer.value.toSet())
                }

                else -> {
                    null
                }
            } ?: return null
        return RemoteAnswer(writer, row.claims.toSessions(), row.connected, told)
    }

    fun encode(event: Event): DataValue = values.encode(event)

    fun event(value: DataValue): Event = values.event(value)

    /** A value of a type this deployment does not know is one it cannot share, not a failure. */
    @Suppress("TooGenericExceptionCaught") // A binding is generated or written by an extension and may throw anything.
    private fun <T : Any> portable(read: () -> T?): T? =
        try {
            read()
        } catch (failure: Exception) {
            log.fine("Not readable outside its engine: $failure")
            null
        }

    private companion object {
        val log: Logger = Logger.getLogger(ObservationCodec::class.java.name)
    }
}

private object DataValueKeys {
    fun of(
        key: LiveKey<*>,
        values: StoredCodec,
    ): String =
        key.identities.toSortedMap().entries.joinToString("\n") { (role, identity) ->
            "$role ${DataValue.serializer.toJsonCode(values.encode(identity))}"
        }
}

internal fun Map<Session, String>.toWire(): List<ClaimedSession> =
    map { (session, claim) -> ClaimedSession(session = session.toWire(), claim = claim) }.sortedBy { it.claim }

internal fun List<ClaimedSession>.toSessions(): Map<Session, String> = associate { it.session.toSession() to it.claim }

private fun ContentReport.toWire(): WireReport =
    when (this) {
        ContentReport.Idle -> WireReport.IDLE
        ContentReport.Waiting -> WireReport.WAITING
        is ContentReport.Active -> WireReport.ActiveWrapper(PublicationId(value = publication))
        is ContentReport.Failed -> WireReport.FailedWrapper(message)
    }

internal fun WireReport.toReport(): ContentReport =
    when (this) {
        WireReport.WAITING -> ContentReport.Waiting
        is WireReport.ActiveWrapper -> ContentReport.Active(value.value)
        is WireReport.FailedWrapper -> ContentReport.Failed(value)
        else -> ContentReport.Idle
    }

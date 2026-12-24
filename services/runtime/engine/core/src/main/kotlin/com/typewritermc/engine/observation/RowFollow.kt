package com.typewritermc.engine.observation

import com.typewritermc.identity.EngineId
import com.typewritermc.services.libs.communicator.kv.LeaseChange
import com.typewritermc.services.libs.communicator.kv.LeaseEntry
import com.typewritermc.services.libs.communicator.kv.LeaseState
import skirout.editor.v1.watch.ObservationRow
import java.util.logging.Logger

/**
 * Turns what the follow of the observations bucket reports into changes of the [RemoteState]. The answers to a want have
 * none until its follow caught up, so a value is never missing only because it was not read yet. It skips the rows of
 * this run, [own], and each row whose key and value name different runs. A want the producers here cannot
 * [answer][canAnswer] counts as none.
 */
internal class RowFollow(
    private val codec: ObservationCodec,
    private val own: String,
    private val canAnswer: (Wanted) -> Boolean,
) {
    // The filter writer may request a new follow before the reader processes the old close.
    @Volatile
    private var requested: Map<String, Wanted> = emptyMap()
    private val topics = HashMap<String, Wanted>()
    private val loading = HashMap<Wanted, LinkedHashMap<String, RemoteAnswer>>()
    private val engines = LinkedHashMap<String, RemoteEngine>()

    /** Tells which want each of the [wanted] topics is, before the follow of any of them opens. */
    fun name(wanted: Map<String, Wanted>) {
        requested = wanted
    }

    /** What [change] does to the state, or null when nothing. */
    fun apply(change: LeaseChange<EngineId, RowBody>): ((RemoteState) -> RemoteState)? =
        when (change) {
            is LeaseChange.Opened -> {
                tokenOfFilter(change.filter)?.let { token ->
                    requested[token]?.let { wanted ->
                        topics[token] = wanted
                        loading[wanted] = LinkedHashMap()
                    }
                }
                null
            }

            is LeaseChange.Closed -> {
                tokenOfFilter(change.filter)?.let(topics::remove)?.let { wanted ->
                    loading -= wanted
                    ({ state: RemoteState -> state.copy(mirrors = state.mirrors - wanted) })
                }
            }

            is LeaseChange.Caught -> {
                caught(change.filter)
            }

            is LeaseChange.Put -> {
                RowKey.parse(change.key)?.let { put(it, change.entry) }
            }

            is LeaseChange.Expired -> {
                RowKey.parse(change.key)?.let(::gone)
            }
        }

    private fun caught(filter: String): ((RemoteState) -> RemoteState)? {
        if (filter == RowKey.every(RowKind.PRODUCER)) {
            val known = engines.toMap()
            return { it.copy(engines = known) }
        }
        val wanted = tokenOfFilter(filter)?.let(topics::get) ?: return null
        val rows = loading.remove(wanted) ?: return null
        return { it.copy(mirrors = it.mirrors + (wanted to Mirrors.Rows(rows))) }
    }

    private fun put(
        key: RowKey,
        entry: LeaseEntry<EngineId, RowBody>,
    ): ((RemoteState) -> RemoteState)? {
        val held = entry.state as? LeaseState.Held ?: return gone(key)
        if (held.activation == own || tokenOf(held.activation) != key.run) return null
        val writer = RowWriter(held.holder, held.activation, key.service)
        return when (val row = entry.value.row) {
            is ObservationRow.ProducerWrapper if key.kind == RowKind.PRODUCER -> {
                val engine = RemoteEngine(writer, row.value.values.toSet(), row.value.events.toSet(), row.value.content)
                engines[key.text] = engine
                ({ state -> state.engines?.let { state.copy(engines = it + (key.text to engine)) } ?: state })
            }

            is ObservationRow.InterestWrapper if key.kind == RowKind.INTEREST -> {
                val wanted = codec.wanted(row.value.watched)?.takeIf(canAnswer) ?: return refused(key, writer)
                val interest = RemoteInterest(writer, wanted, row.value.watches.toSet())
                ({ it.copy(interests = it.interests + (key.text to interest)) })
            }

            is ObservationRow.MirrorWrapper if key.kind == RowKind.MIRROR -> {
                val answer = codec.answer(writer, row.value) ?: return null
                answers(key) { it + (key.text to answer) }
            }

            else -> {
                null
            }
        }
    }

    /** A row that was readable before asks for nothing any more. */
    private fun refused(
        key: RowKey,
        writer: RowWriter,
    ): ((RemoteState) -> RemoteState)? {
        log.warning("Skipped a want of ${writer.engine} with keys its type does not declare")
        return gone(key)
    }

    private fun gone(key: RowKey): ((RemoteState) -> RemoteState)? =
        when (key.kind) {
            RowKind.PRODUCER -> {
                engines -= key.text
                ({ state -> state.engines?.let { state.copy(engines = it - key.text) } ?: state })
            }

            RowKind.INTEREST -> {
                ({ it.copy(interests = it.interests - key.text) })
            }

            RowKind.MIRROR -> {
                answers(key) { it - key.text }
            }
        }

    /** Changes the answers to the want of [key]: where they load until the follow caught up, in the state from then on. */
    private fun answers(
        key: RowKey,
        change: (Map<String, RemoteAnswer>) -> Map<String, RemoteAnswer>,
    ): ((RemoteState) -> RemoteState)? {
        val wanted = topics[key.topic] ?: return null
        loading[wanted]?.let { rows ->
            loading[wanted] = LinkedHashMap(change(rows))
            return null
        }
        return { state ->
            when (val rows = state.mirrors[wanted]) {
                is Mirrors.Rows -> state.copy(mirrors = state.mirrors + (wanted to Mirrors.Rows(change(rows.rows))))
                else -> state
            }
        }
    }

    private fun tokenOfFilter(filter: String): String? = RowKey.parse(filter)?.takeIf { it.kind == RowKind.MIRROR }?.topic

    private companion object {
        val log: Logger = Logger.getLogger(RowFollow::class.java.name)
    }
}

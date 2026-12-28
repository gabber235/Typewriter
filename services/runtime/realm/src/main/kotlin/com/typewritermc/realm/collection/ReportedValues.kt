package com.typewritermc.realm.collection

import com.typewritermc.discovery.ReportedChoice
import com.typewritermc.discovery.ReportedLimit
import com.typewritermc.discovery.runExtension
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineDefinition
import com.typewritermc.identity.EngineId
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.ReportingServer
import com.typewritermc.realm.authoring.SearchMatch
import com.typewritermc.realm.authoring.SearchQuery
import com.typewritermc.realm.authoring.SearchText
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.realmServers
import com.typewritermc.realm.authoring.reportingServers
import com.typewritermc.realm.authoring.storedCodec
import com.typewritermc.types.canonicalValueKey
import com.typewritermc.types.requireValid
import skirout.editor.v1.checking.ServerAnswer
import skirout.editor.v1.checking.ServerFact
import skirout.editor.v1.collection.ReportedCollection
import skirout.editor.v1.collection.ReportedOnServer
import skirout.editor.v1.collection.ReportedRow
import skirout.editor.v1.collection.ReportedRows
import skirout.editor.v1.type_catalog.DataValue

/**
 * Reads what the servers of the realm report of the type [source] names, each value once, or those of its `only` that a
 * creator can find here. A type can also hold a reported value, and then the servers say what to pick of it. What a creator
 * wrote out as [search] is offered too when no server lists it and none that reported would refuse it. For the type of a
 * server it reads the servers themselves.
 */
internal fun AuthoringView.readReported(
    source: ReportedCollection,
    search: String,
    from: Int,
    limit: Int,
): ReportedRows {
    require(from >= 0) { "A search range cannot start before the first match." }
    val only = source.only
    require(only == null || only.size <= MAX_ONLY) { "A read asks about at most $MAX_ONLY values." }
    return read { reads ->
        with(reads) {
            val type = source.type.requireValid()
            if (type == EngineDefinition.id) return@read listedServers(only, search, from, limit)
            val choice = requireNotNull(extensions.reported.choice(type)) { "Servers report nothing about this type." }
            val asked =
                only?.mapTo(linkedSetOf()) { value ->
                    runExtension({ storedCodec.decode(choice.type, value) }) {
                        throw IllegalArgumentException("A read asks about something that is no ${choice.reported.label}.", it)
                    }
                }
            val limits = extensions.reported.limits(choice.type).filter { it.blocks && it.reported === choice.reported }
            val values = ReportedValues(choice, limits, reportingServers(choice.reported))
            val found = values.found(asked, search)
            ReportedRows(
                rows = found.drop(from).take(limit).map { values.row(it) },
                total = found.size,
                guidance = values.guidance(),
            )
        }
    }
}

/** The servers of the realm by name, or those of [only], that [search] finds. */
context(reads: RealmReads)
private fun listedServers(
    only: List<DataValue>?,
    search: String,
    from: Int,
    limit: Int,
): ReportedRows {
    val servers = realmServers()
    val rows =
        servers
            .orEmpty()
            .map { (engine, name) ->
                ReportedRow(
                    key = storedCodec.encode(EngineDefinition.id, Engine(EngineId(engine))),
                    label = name,
                    servers = emptyList(),
                    refusal = null,
                )
            }.filter { only == null || it.key in only }
    val query = SearchQuery.of(search)
    val found =
        if (query == null) {
            rows
        } else {
            rows
                .mapNotNull { row -> query.match(SearchText.named(row.label))?.let { it to row } }
                .sortedWith(compareBy { it.first })
                .map { it.second }
        }
    val guidance =
        when {
            servers == null -> "Typewriter is still reading which servers there are."
            servers.isEmpty() -> "This realm has no game servers."
            else -> null
        }
    return ReportedRows(rows = found.drop(from).take(limit), total = found.size, guidance = guidance)
}

/** One [value] as creators write it, with how it is stored. */
private class WrittenValue(
    val value: Any,
    val name: String,
    val stored: DataValue,
)

/**
 * What the [servers] say about the values of [choice], and the [limits] these must meet there. The servers are null while
 * the realm did not read what they say.
 */
private class ReportedValues(
    private val choice: ReportedChoice,
    private val limits: List<ReportedLimit>,
    private val servers: List<ReportingServer>?,
) {
    private val listed: Set<Any> = servers.orEmpty().flatMapTo(linkedSetOf()) { it.facts?.keys.orEmpty() }

    /** The values of [only], or of all servers when it is null, that [search] finds, in order. */
    context(reads: RealmReads)
    fun found(
        only: Set<Any>?,
        search: String,
    ): List<WrittenValue> {
        val candidates =
            only?.filter { isListed(it) || isOffered(it) }
                ?: listed.mapNotNull { runExtension({ choice.plain(it) }) { null } }
        val named = candidates.mapNotNull { named(it) }.sortedWith(compareBy({ it.name }, { it.stored.canonicalValueKey() }))
        val query = SearchQuery.of(search) ?: return named
        val matches =
            named
                .mapNotNull { value -> query.match(SearchText.named(value.name))?.let { it to value } }
                .sortedWith(compareBy<Pair<SearchMatch, WrittenValue>> { it.first })
                .map { it.second }
        val continued = continued(search.trim()).filter { only == null || it in only }
        val found = continued.mapNotNull { named(it) } + matches.filter { it.value !in continued }
        val written = choice.written(search.trim()) ?: return found
        val leftOut = (only != null && written !in only) || found.any { it.value == written }
        if (leftOut || (!isListed(written) && !isOffered(written))) return found
        return found + listOfNotNull(named(written))
    }

    /** The values the extension leads to from [text], given what each server says. */
    private fun continued(text: String): Set<Any> =
        runExtension({ choice.continued(text) { key -> servers.orEmpty().mapNotNull { it.facts?.get(key) } }.toSet() }) { emptySet() }

    /** Whether some server has what [value] holds, though maybe not the whole value. */
    private fun isListed(value: Any): Boolean = keyOf(value) in listed

    /** Null for a value the extension fails to read. */
    private fun keyOf(value: Any): Any? = runExtension({ choice.key(value) }) { null }

    /** Whether a creator can write out [value], which no server lists. */
    private fun isOffered(value: Any): Boolean {
        val name = runExtension({ choice.named(value) }) { null } ?: return false
        return choice.written(name) == value && refusal(value) == null
    }

    /** Null for a value the extension fails to write out. */
    context(reads: RealmReads)
    private fun named(value: Any): WrittenValue? =
        runExtension({ WrittenValue(value, choice.named(value), storedCodec.encode(choice.type, value)) }) { null }

    context(reads: RealmReads)
    fun row(value: WrittenValue): ReportedRow =
        ReportedRow(
            key = value.stored,
            label = value.name,
            servers = servers.orEmpty().map { onServer(value, it) },
            refusal = refusal(value.value),
        )

    context(reads: RealmReads)
    private fun onServer(
        value: WrittenValue,
        server: ReportingServer,
    ): ReportedOnServer {
        val fact = server.facts?.get(keyOf(value.value))
        val says =
            when {
                // What a server says of the key is in the words below, and would make every state of one block long.
                fact != null && !choice.isKey -> ServerFact.FactsWrapper(DataValue.NULL)

                fact != null -> ServerFact.FactsWrapper(storedCodec.encode(choice.reported.fact, fact))

                server.facts != null -> ServerFact.MISSING

                else -> checkNotNull(server.silence)
            }
        return ReportedOnServer(
            answer = ServerAnswer(engine = server.engine, name = server.name, says = says),
            connected = server.connected,
            detail = fact?.let { problem(value.value, server) ?: runExtension({ choice.describe(value.value, it) }) { null } },
        )
    }

    /**
     * Why content cannot hold [value]: a check refuses one that a server reported not to have, or that does not fit what it
     * reported. An open value may come from elsewhere, and a server that never reported refuses nothing.
     */
    private fun refusal(value: Any): String? {
        val key = keyOf(value)
        val lacking = servers.orEmpty().filter { !choice.reported.open && it.facts != null && key !in it.facts }
        val unfit = servers.orEmpty().groupBy({ problem(value, it) }, { it.name }).filterKeys { it != null }
        return buildList {
            if (lacking.isNotEmpty()) add("Does not exist on ${lacking.joinToString { it.name }}.")
            unfit.forEach { (problem, names) -> add("On ${names.joinToString()}: $problem") }
        }.joinToString(" ").ifEmpty { null }
    }

    /** The first thing about [value] that does not fit what [server] says, or null when it fits or the server lacks it. */
    private fun problem(
        value: Any,
        server: ReportingServer,
    ): String? =
        limits.firstNotNullOfOrNull { limit ->
            runExtension({ server.facts?.get(limit.key(value))?.let { limit.problem(value, it) } }) { null }
        }

    /** Why values can be absent, or null when every server of the realm listed its own. */
    fun guidance(): String? {
        if (servers == null) return "Typewriter is still reading what the servers have."
        if (servers.isEmpty()) return "This realm has no game servers that could list anything."
        val (unable, silent) = servers.filter { it.facts == null }.partition { it.silence == ServerFact.CANNOT_TELL }
        return listOfNotNull(
            silent.takeIf { it.isNotEmpty() }?.let { "No report came in yet from ${it.joinToString { server -> server.name }}." },
            unable.takeIf { it.isNotEmpty() }?.let { "${it.joinToString { server -> server.name }} cannot list these." },
        ).joinToString(" ").ifEmpty { null }
    }
}

private const val MAX_ONLY = 200

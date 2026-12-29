package com.typewritermc.realm.authoring

import com.typewritermc.discovery.ReportedKey
import com.typewritermc.discovery.runExtension
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.loader.api.GameServer
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.StoredCodec
import com.typewritermc.types.use
import kotlinx.serialization.json.JsonElement
import skirout.editor.v1.checking.CheckEvidence
import skirout.editor.v1.checking.ServerAnswer
import skirout.editor.v1.checking.ServerFact
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.typed_value.PortableValue
import kotlin.reflect.KClass
import kotlin.reflect.safeCast

/**
 * What a view knows about the realm's game servers. [servers] holds every one its topology lists, by engine id, or null
 * while that is unknown. [reports] holds for each type of report that was read what each of them last stored, by the same
 * id. A report is kept as stored, since a new catalog reads it with other classes.
 */
data class ServerKnowledge(
    val servers: Map<String, GameServer>?,
    val reports: Map<TypeDefinitionId, Map<String, JsonElement>>,
) {
    companion object {
        val UNKNOWN = ServerKnowledge(null, emptyMap())
    }
}

/** The servers the topology lists, each engine id with its name, in the order creators read them. Null while unknown. */
private data object ListedServers : InputKey<RealmEnvironment, List<Pair<String, String>>?> {
    override fun read(environment: RealmEnvironment): List<Pair<String, String>>? = environment.view.servers.listed()
}

private fun ServerKnowledge.listed(): List<Pair<String, String>>? =
    servers?.map { (engine, server) -> engine to server.name }?.sortedWith(compareBy({ it.second }, { it.first }))

/** The servers of the realm, each engine id with its name, in the order creators read them. Null while unknown. */
context(reads: RealmReads)
internal fun realmServers(): List<Pair<String, String>>? = reads.read(ListedServers)

/** Whether the server that runs [engine] is connected, apart from the list, so one that drops reruns only who asked. */
private data class ServerConnected(
    val engine: String,
) : InputKey<RealmEnvironment, Boolean> {
    override fun read(environment: RealmEnvironment): Boolean = environment.view.servers.connected(engine)
}

private fun ServerKnowledge.connected(engine: String): Boolean = servers?.get(engine)?.connected == true

/** Whether this view holds the reports of [type]. It does not for a moment after a new catalog brought the type. */
private data class ReportsRead(
    val type: TypeDefinitionId,
) : InputKey<RealmEnvironment, Boolean> {
    override fun read(environment: RealmEnvironment): Boolean = type in environment.view.servers.reports
}

private data class StoredReport(
    val type: TypeDefinitionId,
    val engine: String,
) : InputKey<RealmEnvironment, JsonElement?> {
    override fun read(environment: RealmEnvironment): JsonElement? =
        environment.view.servers.reports[type]
            ?.get(engine)
}

/** The server inputs whose value differs between [before] and this view. */
internal fun AuthoringView.serverChanges(before: AuthoringView): Set<InputKey<RealmEnvironment, *>> {
    val now = servers
    val then = before.servers
    if (now === then) return emptySet()
    return buildSet {
        if (now.listed() != then.listed()) add(ListedServers)
        (now.servers.orEmpty().keys + then.servers.orEmpty().keys)
            .filter { now.connected(it) != then.connected(it) }
            .forEach { add(ServerConnected(it)) }
        (now.reports.keys + then.reports.keys).forEach { type ->
            if ((type in now.reports) != (type in then.reports)) add(ReportsRead(type))
            val later = now.reports[type].orEmpty()
            val earlier = then.reports[type].orEmpty()
            (later.keys + earlier.keys).filter { later[it] != earlier[it] }.forEach { add(StoredReport(type, it)) }
        }
    }
}

/**
 * What the last report of [engine] says about each value of what goes by [asked], or null when it never reported or
 * cannot tell which it has. A report that the loaded extensions cannot read any more counts as none, until the server reports again.
 */
private data class ReportedFacts(
    val asked: TypeDefinitionId,
    val engine: String,
) : RealmQuery<Map<Any, Any>?> {
    context(reads: RealmReads)
    override fun compute(): Map<Any, Any>? {
        val reported = extensions.reported.asked(asked) ?: return null
        val stored = reads.read(StoredReport(reported.report, engine)) ?: return null
        return runExtension({ reported.facts(storedCodec.record(DataValue.serializer.fromJson(stored)) as ServerReport) }) { null }
    }
}

/** Whether [engine] did report on what goes by [asked], and said it cannot tell which it has. Ask it only without facts. */
private data class CannotTell(
    val asked: TypeDefinitionId,
    val engine: String,
) : RealmQuery<Boolean> {
    context(reads: RealmReads)
    override fun compute(): Boolean {
        val reported = extensions.reported.asked(asked) ?: return false
        val stored = reads.read(StoredReport(reported.report, engine)) ?: return false
        return runExtension({ reported.facts(storedCodec.record(DataValue.serializer.fromJson(stored)) as ServerReport) == null }) { false }
    }
}

/** Why [engine] gives no facts about any value of what goes by [asked]. */
context(reads: RealmReads)
private fun silence(
    asked: TypeDefinitionId,
    engine: String,
): ServerFact =
    when {
        reads.read(CannotTell(asked, engine)) -> ServerFact.CANNOT_TELL
        reads.read(ServerConnected(engine)) -> ServerFact.UNREPORTED
        else -> ServerFact.UNREPORTED_OFFLINE
    }

/**
 * One game server and the [facts] its last report gives of each value of a type it has. They are null when it never
 * reported or cannot tell, which [silence] says.
 */
internal class ReportingServer(
    val engine: String,
    val name: String,
    val connected: Boolean,
    val facts: Map<Any, Any>?,
    val silence: ServerFact?,
)

/** What each server of the realm last reported about the values of [reported], or null while that is unknown. */
context(reads: RealmReads)
internal fun reportingServers(reported: ReportedKey): List<ReportingServer>? {
    val servers = reads.read(ListedServers) ?: return null
    if (servers.isNotEmpty() && !reads.read(ReportsRead(reported.report))) return null
    return servers.map { (engine, name) ->
        val facts = reads.read(ReportedFacts(reported.asked, engine))
        ReportingServer(
            engine = engine,
            name = name,
            connected = reads.read(ServerConnected(engine)),
            facts = facts,
            silence = if (facts == null) silence(reported.asked, engine) else null,
        )
    }
}

/**
 * The last report of class [report] of each server of the realm, by the server's name in the order creators read them, or
 * null while that is unknown. A server that never sent one, or one the loaded extensions cannot read any more, has null.
 */
context(reads: RealmReads)
internal fun <R : ServerReport> lastReports(report: KClass<R>): List<Pair<String, R?>>? {
    val servers = reads.read(ListedServers) ?: return null
    val codec = storedCodec
    val type = extensions.reported.reports.firstOrNull { codec.classOf(it) == report }
    if (type == null || (servers.isNotEmpty() && !reads.read(ReportsRead(type)))) return null
    return servers.map { (engine, name) ->
        val stored = reads.read(StoredReport(type, engine))
        name to stored?.let { runExtension({ report.safeCast(codec.record(DataValue.serializer.fromJson(it))) }) { null } }
    }
}

/** Encodes and decodes values of the view's code types. */
context(reads: RealmReads)
internal val storedCodec: StoredCodec get() = StoredCodec(codeCatalog.checked, codeCatalog.nativeBindings)

/** What each game server says about the Kotlin [value] of [reported], or of itself when [reported] is about servers. */
context(reads: RealmReads)
internal fun serversOn(
    reported: ReportedKey,
    value: Any?,
): ServersOn = ServersOn(reported.asked, if (reported.isOfServer) DataValue.NULL else storedCodec.encode(reported.key, checkNotNull(value)))

/**
 * What each game server of the realm says about [value], which is one of the reported type [type]. When [type] is that of
 * a report about servers themselves, [value] is null and each server answers for itself. The answer is null while the
 * topology or the reports are unknown, and nothing when the realm has no servers. A report changes this answer only for
 * the values it says something else about, so a reload reruns only what reads those. A check's evidence holds it as one
 * entry.
 */
internal data class ServersOn(
    val type: TypeDefinitionId,
    val value: DataValue,
) : RealmQuery<List<ServerAnswer>?>,
    EvidenceEntry {
    context(reads: RealmReads)
    override fun compute(): List<ServerAnswer>? {
        val reported = extensions.reported.asked(type) ?: return emptyList()
        val servers = reads.read(ListedServers) ?: return null
        if (servers.isEmpty()) return emptyList()
        if (!reads.read(ReportsRead(reported.report))) return null
        val key = if (reported.isOfServer) null else runExtension({ storedCodec.decode(type, value) }) { return emptyList() }
        return servers.map { (engine, name) ->
            val facts = reads.read(ReportedFacts(type, engine))
            val fact = facts?.get(key ?: Engine(EngineId(engine)))
            val says =
                when {
                    fact != null -> ServerFact.FactsWrapper(storedCodec.encode(reported.fact, fact))
                    facts != null -> ServerFact.MISSING
                    else -> silence(type, engine)
                }
            ServerAnswer(engine = engine, name = name, says = says)
        }
    }

    context(reads: RealmReads)
    override fun entry(): CheckEvidence =
        CheckEvidence.createServers(key = PortableValue(actualType = type.use(), payload = value), expected = reads.read(this))
}

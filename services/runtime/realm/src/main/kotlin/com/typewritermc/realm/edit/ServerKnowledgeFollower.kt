package com.typewritermc.realm.edit

import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.loader.api.GameServer
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.ServerKnowledge
import com.typewritermc.realm.storage.Retries
import com.typewritermc.realm.storage.StoredRepository
import com.typewritermc.realm.storage.ownerKey
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.map
import kotlinx.serialization.json.JsonElement
import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeId

/**
 * Keeps what the authoring view knows about the realm's game servers equal to the [servers] of the topology and to the
 * reports they stored. A server that is offline keeps its last report, and one that left the topology is gone from the
 * view with it.
 */
internal class ServerKnowledgeFollower(
    private val servers: StateFlow<Map<String, GameServer>?>,
    private val stored: StoredRepository,
    private val views: AuthoringViewStore,
    private val owner: RealmAuthoringOwner,
    private val retries: Retries,
) {
    /** Reads everything anew after each change of the topology, the reports or the catalog, so no change can get lost. */
    @OptIn(ExperimentalCoroutinesApi::class)
    suspend fun follow() =
        views.changes
            .map { views.read { it.catalog.generation to it.catalog.extensions.reported.reports } }
            .distinctUntilChanged()
            .flatMapLatest { (_, reports) -> servers.combine(stored.changes(reports.mapTo(linkedSetOf(), ::storedAs))) { _, _ -> } }
            .conflate()
            .collect { retries.until("realm.servers.read", "realm-servers-read-failed") { owner.know(read()) } }

    private fun read(): ServerKnowledge {
        val listed = servers.value ?: return ServerKnowledge.UNKNOWN
        return views.capture().use { lease ->
            val catalog = lease.root.catalog
            val codec = StoredCodec(catalog.checked, catalog.nativeBindings)
            val engines = listed.keys.associateBy { codec.encode(Engine(EngineId(it))).ownerKey() }
            val reports = catalog.extensions.reported.reports
            ServerKnowledge(listed, reports.associateWith { reportsOf(it, engines) })
        }
    }

    /** The stored reports of [type] by engine id; [engines] gives the id of each engine by its owner key. */
    private fun reportsOf(
        type: TypeDefinitionId,
        engines: Map<String, String>,
    ): Map<String, JsonElement> =
        buildMap {
            var cursor: String? = null
            do {
                val page = stored.rows(storedAs(type), cursor, PAGE)
                page.rows.forEach { (address, report) ->
                    val owner = address.owners.singleOrNull() ?: return@forEach
                    engines[owner]?.let { put(it, report) }
                }
                cursor = page.cursor
            } while (!page.finished)
        }

    private companion object {
        /** Few, since one report can be large. */
        const val PAGE = 16
    }
}

/** How storage names the declaration of the stored records of [type], which code declares. */
private fun storedAs(type: TypeDefinitionId): String =
    StoredDeclaration.serializer.toJsonCode(StoredDeclaration.DeclaredWrapper((type.typeId as TypeId.DeclaredWrapper).value.value))

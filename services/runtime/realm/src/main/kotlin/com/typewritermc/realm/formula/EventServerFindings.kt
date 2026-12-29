package com.typewritermc.realm.formula

import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.events.DeadlineLinks
import com.typewritermc.events.StartsOnServerFields
import com.typewritermc.events.VariableLinks
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineDefinition
import com.typewritermc.identity.EngineId
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.linksAtEnd
import com.typewritermc.realm.authoring.realmServers
import com.typewritermc.realm.authoring.storedCodec
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.unwrapNamed
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.DataValue
import skirout.kernel.v1.resource_id.ResourceId

/**
 * That the server the event [resource] runs its links on is none of the realm's, so they never start. An event of a player
 * runs them where that player is and leaves the choice alone. Read through [EntryFindings], which asks only an entry that
 * can start on a server.
 */
internal data class EventServerFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val chosen =
            tracked()
                .record(resource)
                ?.valueAt(StartsOnServerFields.server.path)
                ?.unwrapNamed()
        if (chosen == null || chosen == DataValue.NULL) return emptyList()
        val followed = listOf(VariableLinks.id, DeadlineLinks.id).flatMap { linksAtEnd(resource, it, TraversalDirection.FORWARD) }
        if (followed.any { isForPlayer(it.second) }) return emptyList()
        val servers = realmServers() ?: return emptyList()
        val listed = servers.map { (engine, _) -> storedCodec.encode(EngineDefinition.id, Engine(EngineId(engine))).unwrapNamed() }
        if (chosen in listed) return emptyList()
        return listOf(
            ContentFinding(SERVER_GONE, MESSAGE, StartsOnServerFields.server.path.on(resource), severity = DiagnosticSeverity.WARNING),
        )
    }
}

private const val SERVER_GONE = "event_server_gone"
private const val MESSAGE = "This realm no longer has the chosen server, so the links never run. Choose another one, or leave it empty."

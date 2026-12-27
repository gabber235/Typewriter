package com.typewritermc.realm.edit

import com.typewritermc.identity.PrincipalId
import com.typewritermc.protocol.transport.ServiceRouteScope
import com.typewritermc.protocol.transport.generated.memberNameQuery
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import skirout.editor.v1.authoring.AuthoringInvalid
import skirout.kernel.v1.record_id.RecordId
import skirout.kernel.v1.record_id.RecordIdKey
import skirout.kernel.v1.session_id.EngineId
import skirout.service.v1.topology.GetMemberNameRequest
import skirout.service.v1.topology.GetMemberNameResponse
import kotlin.time.Duration.Companion.seconds

/**
 * Who may save a value a server gave for a field, as the realm finds it when the value arrives. The broker lets every
 * host that could run a realm reach the route, so only the service [host], which runs this one, is trusted, and nothing is
 * gained by trusting it less: this realm runs in the same process. What the host says is checked all the same, because the
 * server took its time: the user must be a member now, as every edit of a user needs, and the engine must be in
 * [attached], the topology of this realm. What cannot be checked is not allowed.
 */
internal class FieldEditAuthority(
    private val host: String,
    private val attached: () -> Map<String, String>?,
    private val communicator: Communicator,
) {
    /** What is wrong with a request [service] sent, or null for the host. */
    fun refusalOf(service: String): AuthoringInvalid? =
        if (service == host) null else invalidRequest("not_host", "Only the host of this realm saves what a server gave for a field.")

    /** Whether a value that [engine] gave may be saved for [user] now. It asks the backend, so it runs outside admission. */
    suspend fun standing(
        user: String,
        engine: EngineId,
    ): FieldEditStanding {
        val engines = attached() ?: return FieldEditStanding.Unverified
        if (engine.value !in engines) {
            return FieldEditStanding.Forbidden(invalidRequest("unknown_engine", "The server that gave the value is no part of this realm."))
        }
        val scope = ServiceRouteScope(host)
        val request = GetMemberNameRequest(userId = RecordId(table = PrincipalId.USER, key = RecordIdKey.StringWrapper(user)))
        val reply = communicator.request(scope.memberNameQuery, scope, request, timeout = ANSWER_WITHIN)
        return when ((reply as? CommunicationResult.Success)?.value) {
            is GetMemberNameResponse.FoundWrapper -> {
                FieldEditStanding.Allowed
            }

            is GetMemberNameResponse.NotFoundErrorWrapper -> {
                FieldEditStanding.Forbidden(invalidRequest("not_member", "The user is no member of the organization any more."))
            }

            else -> {
                FieldEditStanding.Unverified
            }
        }
    }

    private companion object {
        /** Below what the host waits for this realm, so it hears that the user could not be checked. */
        val ANSWER_WITHIN = 3.seconds
    }
}

/** Whether a filled field may be saved. It never keeps an ask that was saved before from finding its commit. */
sealed interface FieldEditStanding {
    data object Allowed : FieldEditStanding

    data class Forbidden(
        val problem: AuthoringInvalid,
    ) : FieldEditStanding

    /** The backend or the topology did not answer, so nobody knows. */
    data object Unverified : FieldEditStanding
}

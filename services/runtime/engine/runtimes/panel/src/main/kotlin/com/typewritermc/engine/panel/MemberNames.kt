package com.typewritermc.engine.panel

import com.typewritermc.identity.PrincipalId
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.protocol.transport.ServiceRouteScope
import com.typewritermc.protocol.transport.generated.memberNameQuery
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import kotlinx.coroutines.flow.StateFlow
import skirout.kernel.v1.record_id.RecordId
import skirout.kernel.v1.record_id.RecordIdKey
import skirout.service.v1.topology.GetMemberNameRequest
import skirout.service.v1.topology.GetMemberNameResponse
import kotlin.time.Duration.Companion.seconds

/**
 * What to call a panel user in the game. The backend gives [service] the name of the user's verified login, and only
 * for a member of the service's own organization. Nothing a tab says about its user is used.
 */
class MemberNames(
    private val messaging: StateFlow<HostedMessagingSession?>,
    private val service: String,
) {
    /** The name of [user] on one short line, or their id when the backend gives none, so there is always someone named. */
    suspend fun of(user: PrincipalId): String = asked(user)?.onOneLine() ?: user.id

    private suspend fun asked(user: PrincipalId): String? {
        val scope = ServiceRouteScope(service)
        val request = GetMemberNameRequest(userId = RecordId(table = "user", key = RecordIdKey.StringWrapper(user.id)))
        val reply = messaging.value?.communicator?.request(scope.memberNameQuery, scope, request, timeout = ANSWER_WITHIN)
        val answer = (reply as? CommunicationResult.Success)?.value
        return (answer as? GetMemberNameResponse.FoundWrapper)?.value?.name
    }

    private companion object {
        /** A player is asked without the name rather than late. */
        val ANSWER_WITHIN = 3.seconds
    }
}

/** Users choose their name, so it must not look like a line of its own or carry the game's formatting. */
private fun String.onOneLine(): String? =
    map { if (it.isISOControl() || it == FORMATTING) ' ' else it }
        .joinToString("")
        .trim()
        .take(LONGEST_NAME)
        .ifEmpty { null }

private const val FORMATTING = '§'
private const val LONGEST_NAME = 48

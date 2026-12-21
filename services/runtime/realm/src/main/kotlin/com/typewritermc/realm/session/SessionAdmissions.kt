package com.typewritermc.realm.session

import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.realm.storage.StoredRepository
import com.typewritermc.services.libs.communicator.kv.KeyValueBucket
import com.typewritermc.services.libs.communicator.kv.KeyValueChange
import com.typewritermc.services.libs.communicator.kv.KeyValueWatch
import okio.ByteString.Companion.toByteString
import skirout.service.v1.session.SessionEntry
import skirout.service.v1.session.SessionState
import java.io.IOException

/** Only a new holder can admit a forgotten identity. A watch replay and a lease renewal carry the same claim. */
internal class SessionAdmissions(
    private val repository: StoredRepository,
    private val encode: (Identity) -> String,
) {
    suspend fun follow(bucket: KeyValueBucket) {
        val watch = bucket.watch(">")
        if (watch is KeyValueWatch.Failed) throw watch.cause
        val seen = mutableMapOf<String, ByteArray>()
        (watch as KeyValueWatch.Watching).changes.collect { change ->
            when (change) {
                is KeyValueChange.Put -> {
                    val entry = change.entry
                    if (!entry.value.contentEquals(seen[entry.key])) {
                        accept(entry.key, entry.value)
                        seen[entry.key] = entry.value
                    }
                }

                is KeyValueChange.Expired -> {
                    seen.remove(change.key)
                    expire(change.key)
                }

                KeyValueChange.Caught -> {
                    Unit
                }
            }
        }
        error("Session watch ended")
    }

    fun expire(key: String) {
        val parts = key.split('.', limit = 3)
        if (parts.size != 3 || parts.any { it.isBlank() }) return
        val owner = encode(Session(Protagonist(PrincipalId(parts[0], parts[1])), SessionId(parts[2])))
        repository.lifetime(owner)?.let { repository.purge(owner, true, it) }
    }

    fun accept(
        key: String,
        bytes: ByteArray,
    ) {
        val entry =
            try {
                SessionEntry.serializer.fromBytes(bytes.toByteString())
            } catch (_: IOException) {
                return
            } catch (_: IllegalArgumentException) {
                return
            }
        val claim = (entry.state as? SessionState.HeldWrapper)?.value ?: return
        val principal = entry.protagonist.principal
        if (!key.startsWith("${principal.kind}.${principal.id}.")) return
        val player = Protagonist(PrincipalId(principal.kind, principal.id))
        val session = Session(player, SessionId(key.substringAfterLast('.')))
        repository.admit(encode(Engine(EngineId(claim.holder.value))))
        repository.admit(encode(session))
        repository.admitSession(encode(player), key, "${claim.connected}:${claim.holder.value}")
    }
}

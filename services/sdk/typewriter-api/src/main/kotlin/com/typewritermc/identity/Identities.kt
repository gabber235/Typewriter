package com.typewritermc.identity

import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterType
import java.util.UUID

/**
 * Something Typewriter tracks across engines by a stable id: values keyed by an identity end when it ends.
 */
@TypewriterRecordContract
interface Identity

/**
 * Who an identity acts for: a Minecraft player is `PrincipalId("minecraft", <uuid>)`, a panel user
 * `PrincipalId("user", <user id>)`.
 */
@TypewriterType(id = PRINCIPAL_ID_TYPE_ID)
data class PrincipalId(
    val kind: String,
    val id: String,
) {
    init {
        require(kind.isNotBlank()) { "A principal kind is not blank." }
        require(id.isNotBlank()) { "A principal id is not blank." }
    }

    override fun toString(): String = "$kind:$id"

    companion object {
        /** The kind of a Minecraft player, whose id is the player's UUID. */
        const val MINECRAFT: String = "minecraft"

        /** The kind of a panel user, whose id is the Typewriter user id. */
        const val USER: String = "user"

        /** The kind of a registered service, such as the host of an engine, whose id is its service id. */
        const val SERVICE: String = "service"

        /** The kind of a Realm acting on its own, such as when it creates its root, whose id is the Realm id. */
        const val REALM: String = "realm"
    }
}

/** The one actor a protagonist is, across every engine and connection it has. */
@TypewriterType(id = PROTAGONIST_TYPE_ID)
data class Protagonist(
    val principal: PrincipalId,
) : Identity

/**
 * One engine of a Realm: the topology engine instance id, `panel.<realm id>` for the Realm's panel engine, or
 * `local.<realm id>` for an engine of a host running without topology. It survives restarts and ends when the engine
 * leaves the topology. Engine ids order by their text, so two engines claiming a session at the same instant agree on
 * which one holds it.
 */
@TypewriterType(id = ENGINE_ID_TYPE_ID)
@JvmInline
value class EngineId(
    val value: String,
) : Comparable<EngineId> {
    init {
        require(value.isNotBlank()) { "An engine id is not blank." }
    }

    override fun compareTo(other: EngineId): Int = value.compareTo(other.value)

    override fun toString(): String = value
}

/** One engine as an identity. */
@TypewriterType(id = ENGINE_TYPE_ID)
data class Engine(
    val id: EngineId,
) : Identity

/**
 * One connection of a protagonist, chosen by its engine kind: the player UUID for Minecraft, which survives server
 * moves, or a per tab id for the panel, which survives reloads.
 */
@TypewriterType(id = SESSION_ID_TYPE_ID)
@JvmInline
value class SessionId(
    val value: String,
) {
    init {
        require(value.isNotBlank()) { "A session id is not blank." }
    }

    override fun toString(): String = value
}

/** One connection of a protagonist as an identity. A protagonist is online while it has at least one. */
@TypewriterType(id = SESSION_TYPE_ID)
data class Session(
    val protagonist: Protagonist,
    val id: SessionId,
) : Identity

/**
 * The session of the Minecraft player [uuid]: its protagonist is the Minecraft principal of the UUID, and a player has
 * one session at a time, named by its UUID, so a rejoin continues it.
 */
fun minecraftSession(uuid: UUID): Session =
    Session(Protagonist(PrincipalId(PrincipalId.MINECRAFT, uuid.toString())), SessionId(uuid.toString()))

const val PRINCIPAL_ID_TYPE_ID = "60a703e94ff44e5caf8fadef597476a1"
const val PROTAGONIST_TYPE_ID = "81f43d035dbf4f93b6f01d2e7148b692"
const val ENGINE_ID_TYPE_ID = "1964edcd729c4036a064eb4c6694b16e"
const val ENGINE_TYPE_ID = "179cbcba5fa841c4b5e87930c86da314"
const val SESSION_ID_TYPE_ID = "2e7e1e1e39a5446da1b54971bd5c8d12"
const val SESSION_TYPE_ID = "201965904cb9466a86f62273c1113abe"

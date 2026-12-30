package com.typewritermc.stored

import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.InstancePath
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterType
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant

/** One [run] of a server, from when it starts until it stops. */
@TypewriterType(id = "b768fc464df142b9bd82009df8fbe021")
data class ServerRun(
    val engine: Engine,
    val run: String,
)

/** The server [engine] is on in this [run], until [at] unless it says so again. What it told with [tellOverrides] counts as long. */
@TypewriterType(id = "6890608499a3494f9a2c9b17f7317e32")
data class ServerOn(
    @Key val engine: Engine,
    val run: String,
    override val at: Instant,
) : Due

/**
 * What overrides make of the row [of] a variable, told [by] the servers that worked it out, since the realm runs none. It
 * has the [values] that read as something else by the id of their field, or the one value of the variable by no text.
 *
 * It counts while one of those servers is on. It stays after that, so a server that comes back changes only what is
 * different by then.
 */
@TypewriterType(id = "4ebbe715608e4439badd51133febe4dd")
data class ToldOverrides(
    @Key val of: Identity,
    val by: List<ServerRun>,
    val values: Map<String, ToldValue>,
) : Stored

/** What one value reads as, written as JSON, because of the [overrides] in force, from the lowest priority to the highest. */
@TypewriterType(id = "35e844ecbe954387b75c1a36aa42b5fd")
data class ToldValue(
    val value: String,
    val overrides: List<OverrideInForce>,
)

/**
 * The [override] of the copy at [path]. This is no [identity][com.typewritermc.identity.ResourceIdentity] of it, since what is
 * told does not end with the override but when a server tells something else.
 */
@TypewriterType(id = "590c93e70df44028bb394dd7981d6dc5")
data class OverrideInForce(
    val override: ResourceId,
    val path: InstancePath,
)

/** From now on each variable reads as [told] by [server]. One that is told no values reads as what is saved. */
@Transaction
context(tx: WriteContext)
fun tellOverrides(
    server: ServerRun,
    told: List<ToldOverrides>,
) {
    tx.stayOn(server)
    for (row in told) {
        val place = toldOverrides(row.of)
        val before = tx.read(place)
        if (row.values.isEmpty()) {
            if (before != null) tx.clear(place)
            continue
        }
        // Several servers can say the same, and it counts until the last of them stops.
        val others = if (before?.values == row.values) before.by.filter { it.engine != server.engine } else emptyList()
        tx.set(place, row.copy(by = others + server))
    }
}

/** What [server] told of the rows [of] variables counts no longer, as when their player left. It stays known for when they are back. */
@Transaction
context(tx: WriteContext)
fun leaveOverrides(
    server: ServerRun,
    of: List<Identity>,
) = of.forEach { row ->
    val place = toldOverrides(row)
    val before = tx.read(place) ?: return@forEach
    if (server in before.by) tx.set(place, before.copy(by = before.by - server))
}

/** [server] is still on. It says so well before [ServerOn.at] passes. */
@Transaction
context(tx: WriteContext)
fun keepServerOn(server: ServerRun) = tx.stayOn(server)

/** [server] stops, so nothing it told counts any longer. */
@Transaction
context(tx: WriteContext)
fun turnServerOff(server: ServerRun) {
    if (tx.read(serverOn(server.engine))?.run == server.run) tx.clear(serverOn(server.engine))
}

private fun WriteContext.stayOn(server: ServerRun) {
    val known = read(serverOn(server.engine))
    if (known?.run == server.run && known.at - now > SERVER_ON_FOR / 2) return
    set(serverOn(server.engine), ServerOn(server.engine, server.run, now + SERVER_ON_FOR))
}

/** How long a server counts as on after it last said so. */
val SERVER_ON_FOR = 60.seconds

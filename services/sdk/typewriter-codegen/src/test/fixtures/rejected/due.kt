package fixture

import com.typewritermc.events.Rule
import com.typewritermc.stored.Due
import com.typewritermc.stored.Elapsed
import com.typewritermc.stored.Stored
import com.typewritermc.types.TypewriterType
import kotlin.time.Instant

@TypewriterType(id = "a0000000000000000000000000000885")
data class Fuse(override val at: Instant) : Due

@TypewriterType(id = "a0000000000000000000000000000886")
data class Bomb(val lit: Instant) : Stored

@Rule
suspend fun Elapsed<Fuse>.explode() {} // error: The realm runs a handler of Elapsed, so it must return a transaction.

@Rule
suspend fun Bomb.fuse(): Fuse = Fuse(lit) // error: A maintained rule cannot return a Due, because a Due ends by itself. Store it in a transaction.

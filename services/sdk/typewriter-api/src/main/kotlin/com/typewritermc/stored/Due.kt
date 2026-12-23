package com.typewritermc.stored

import com.typewritermc.events.SubscribedEvent
import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterType
import kotlin.time.Instant

/**
 * A stored value with a time. When [at] passes, the realm runs the [Elapsed] handler of its type once and removes the
 * value, also while no engine runs. Without a handler the value is only removed. Storing another value at the same keys
 * replaces it, and clearing it cancels it. Its precision is seconds.
 */
@TypewriterRecordContract
interface Due : Stored {
    val at: Instant
}

/**
 * The time of [due] has passed. Its handler runs on the realm, so it returns a transaction. The realm commits that
 * transaction and the removal of [due] together.
 */
@TypewriterType(id = "f0700a76e77d403e89e986445f22dd01")
data class Elapsed<D : Due>(
    override val subscription: StoredSubscription,
    val due: D,
) : SubscribedEvent<StoredSubscription>

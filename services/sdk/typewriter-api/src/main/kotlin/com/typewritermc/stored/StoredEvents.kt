package com.typewritermc.stored

import com.typewritermc.events.SubscribedEvent
import com.typewritermc.identity.Identity
import com.typewritermc.types.TypewriterType

/** A handler subscribes to one stored declaration, independently of which holders need it. */
@TypewriterType(id = "f0700a76e77d403e89e986445f22dcfc")
data class StoredSubscription(
    val declaration: String,
)

@TypewriterType(id = "f0700a76e77d403e89e986445f22dcfd")
enum class Because { Tracking, Value }

@TypewriterType(id = "f0700a76e77d403e89e986445f22dcfe")
data class Added<T>(
    override val subscription: StoredSubscription,
    val owner: Identity?,
    val value: T,
    val because: Because,
) : SubscribedEvent<StoredSubscription>

@TypewriterType(id = "f0700a76e77d403e89e986445f22dcff")
data class Changed<T>(
    override val subscription: StoredSubscription,
    val owner: Identity?,
    val old: T,
    val new: T,
) : SubscribedEvent<StoredSubscription>

@TypewriterType(id = "f0700a76e77d403e89e986445f22dd00")
data class Removed<T>(
    override val subscription: StoredSubscription,
    val owner: Identity?,
    val value: T,
    val because: Because,
) : SubscribedEvent<StoredSubscription>

/** One comparison after commit, or at the boundary of a holder's observation. */
fun <T : Any> StoredSubscription.transition(
    owner: Identity?,
    old: T?,
    new: T?,
    because: Because = Because.Value,
): SubscribedEvent<StoredSubscription>? =
    when {
        old == new -> null
        old == null -> Added(this, owner, requireNotNull(new), because)
        new == null -> Removed(this, owner, old, because)
        else -> Changed(this, owner, old, new)
    }

package com.typewritermc.events

import com.typewritermc.identity.Identity
import com.typewritermc.live.Live
import kotlin.reflect.KClass

/**
 * A live value a panel tab may show. Exposing it shows nothing by itself: [permits] decides for each tab when it opens a
 * view of the value and at every renewal. A value without one, or whose check fails, is refused. A check that cannot tell
 * must return false.
 */
interface ExposedLive<T : Live> : EnginePart {
    val live: KClass<T>

    /**
     * Whether [viewer] may have the values whose keys are [bound], by the name of the key. A key that is not in it is asked
     * for every identity, so a value that is private to somebody needs its owner in [bound].
     */
    suspend fun permits(
        viewer: Origin,
        bound: Map<String, Identity>,
    ): Boolean
}

/**
 * An event a panel view may receive from the player it follows, such as a point the player picked for an open inspector.
 * A view only hears it about a player who accepted to be followed by its tab. [permits] decides again for every
 * occurrence, so access revoked while a view is open ends that view. A check that cannot tell must return false.
 *
 * The game engine shares the event with other engines through its own part. This one only opens it to panel users.
 */
interface ExposedPick<E : Event> : EnginePart {
    val event: KClass<E>

    suspend fun permits(viewer: Origin): Boolean
}

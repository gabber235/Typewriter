package com.typewritermc.loader.api

import java.util.concurrent.CopyOnWriteArrayList

/**
 * The projections one host activates, each as its rollout reaches active: a first rollout, each replacement, and each
 * rollback to a retained projection. The loader's Paper plugin registers it as a Bukkit service from enable on, so
 * another plugin can wait until the runtimes the host runs are up, such as a stepped game test that hands its Paper to
 * no attempt before.
 *
 * An observer that attaches while a projection is active hears that projection at once, so it never waits for an
 * activation that came before it, and hears each later activation exactly once, in order. Any thread may activate and
 * observe; observers hear activations on the thread that activates.
 */
class HostRollouts {
    private val observers = CopyOnWriteArrayList<RolloutObserver>()
    private var active: String? = null

    /** [observer] hears the projection active now, if any, and every activation from now on, until the returned handle closes. */
    fun observe(observer: RolloutObserver): AutoCloseable {
        synchronized(this) {
            observers += observer
            active?.let(observer::activated)
        }
        return AutoCloseable { observers -= observer }
    }

    /** The host activated [projection], named by its digest. */
    fun activated(projection: String) {
        synchronized(this) {
            active = projection
            observers.forEach { it.activated(projection) }
        }
    }
}

/** Hears each projection a host activates while attached. Keep it short: it runs on the thread that activates. */
fun interface RolloutObserver {
    /** The host activated [projection], named by its digest. */
    fun activated(projection: String)
}

package com.typewritermc.playtest.plugin

import java.util.concurrent.CompletableFuture
import java.util.concurrent.CompletionStage

/** The reset work registered while a wipe event is being delivered. */
class WipeCompletion {
    private val pending = mutableListOf<CompletableFuture<*>>()
    private var completion: CompletableFuture<Void>? = null

    @Synchronized fun await(work: CompletionStage<*>) {
        check(completion == null) { "Wipe work must be registered before the event returns" }
        pending += work.toCompletableFuture()
    }

    @Synchronized fun finish(): CompletableFuture<Void> =
        completion ?: CompletableFuture
            .allOf(
                *pending.toTypedArray(),
            ).also { completion = it }
}

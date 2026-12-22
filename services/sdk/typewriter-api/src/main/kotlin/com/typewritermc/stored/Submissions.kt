@file:MustUseReturnValues

package com.typewritermc.stored

import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.coroutineContext

/** Installed by the runtime for the lifetime of a chain. A waiting caller does not own admitted work. */
interface Submissions : CoroutineContext.Element {
    suspend fun submit(write: Write): Attempt

    suspend fun submit(write: GuardedWrite): Decision

    override val key: CoroutineContext.Key<*> get() = Key

    companion object Key : CoroutineContext.Key<Submissions>
}

private suspend fun submissions() =
    checkNotNull(coroutineContext[Submissions]) {
        "Stored writes require an executing chain."
    }

suspend fun Write.attempt(): Attempt = submissions().submit(this)

suspend fun Write.ensure(): Decision = attempt().await()

suspend fun GuardedWrite.attempt(): Decision = submissions().submit(this)

suspend fun GuardedWrite.ensure(): Decision = attempt()

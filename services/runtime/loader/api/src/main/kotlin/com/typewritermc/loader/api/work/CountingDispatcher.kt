package com.typewritermc.loader.api.work

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.Runnable
import kotlin.coroutines.ContinuationInterceptor
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext

/**
 * This dispatcher with every task it runs counted in [work] as item `"<task> <coroutine name>"`, for the subjects of
 * the coroutine it continues, from its dispatch until it ran. Whatever runs between two suspensions on it is then in
 * flight work; a narrowed view of it counts as well.
 */
fun CoroutineDispatcher.countedIn(
    work: WorkSource,
    task: String,
): CoroutineDispatcher = CountingDispatcher(this, work, task)

/** A barrier observes counted tasks on their original dispatcher without counting its own resumptions. */
internal fun CoroutineContext.barrierDispatcher(): CoroutineContext =
    (this[ContinuationInterceptor] as? CountingDispatcher)?.dispatcher ?: EmptyCoroutineContext

private class CountingDispatcher(
    val dispatcher: CoroutineDispatcher,
    private val work: WorkSource,
    private val task: String,
) : CoroutineDispatcher() {
    override fun isDispatchNeeded(context: CoroutineContext): Boolean = dispatcher.isDispatchNeeded(context)

    override fun dispatch(
        context: CoroutineContext,
        block: Runnable,
    ) {
        val item = work.begin(context[CoroutineName]?.let { "$task ${it.name}" } ?: task, context[WorkSubjects]?.subjects)
        var dispatched = false
        try {
            dispatcher.dispatch(
                context,
                Runnable {
                    try {
                        block.run()
                    } finally {
                        item.end()
                    }
                },
            )
            dispatched = true
        } finally {
            // Whatever refuses the task ends its item, and the caller still sees why.
            if (!dispatched) item.end()
        }
    }

    override fun limitedParallelism(
        parallelism: Int,
        name: String?,
    ): CoroutineDispatcher = CountingDispatcher(dispatcher.limitedParallelism(parallelism, name), work, task)

    override fun toString(): String = "Counting($dispatcher)"
}

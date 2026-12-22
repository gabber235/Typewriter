package com.typewritermc.events

import kotlinx.coroutines.InternalCoroutinesApi
import kotlinx.coroutines.flow.FlowCollector
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map

/**
 * A provider's immediate view of its owning snapshot. Unlike an asynchronously collected copy,
 * [StateFlow.value] and collection both read the same source, including during synchronous callbacks.
 * [snapshot] must be a pure mapping of the supplied value.
 */
fun <T> StateFlow<T>.ruleState(snapshot: (T) -> RuleAnswer<String>): StateFlow<RuleAnswer<String>> =
    object : StateFlow<RuleAnswer<String>> {
        override val value: RuleAnswer<String> get() = snapshot(this@ruleState.value)
        override val replayCache: List<RuleAnswer<String>> get() = listOf(value)

        @OptIn(InternalCoroutinesApi::class)
        override suspend fun collect(collector: FlowCollector<RuleAnswer<String>>): Nothing {
            this@ruleState.map(snapshot).distinctUntilChanged().collect(collector)
            error("A provider snapshot StateFlow cannot complete")
        }
    }

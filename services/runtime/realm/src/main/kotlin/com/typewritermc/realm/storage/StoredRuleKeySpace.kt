package com.typewritermc.realm.storage

import com.typewritermc.events.BoundRuleInputs

/** Links the address space owned by each maintained stored declaration. */
internal class StoredRuleKeySpace {
    private val producers = mutableMapOf<String, String>()

    fun register(
        rule: String,
        declaration: String,
        keys: Set<String>,
        output: BoundRuleInputs,
    ) {
        val missing = keys - output.slotNames
        require(missing.isEmpty()) { "Stored rule $rule loses invocation keys: ${missing.sorted().joinToString()}" }
        val previous = producers[declaration]
        require(previous == null) { "Stored result $declaration has multiple producers: $previous, $rule" }
        producers[declaration] = rule
    }
}

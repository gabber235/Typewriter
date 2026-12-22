package com.typewritermc.loader.rollout

import java.util.Collections
import java.util.IdentityHashMap

/** Keeps the dependency failure visible beneath framework creation wrappers in rollout replies. */
internal fun Throwable.rolloutFailureReason(): String {
    val seen = Collections.newSetFromMap(IdentityHashMap<Throwable, Boolean>())
    val reasons = mutableListOf<String>()
    var failure: Throwable? = this
    while (failure != null && seen.add(failure)) {
        reasons += failure.message?.takeIf(String::isNotBlank) ?: failure.javaClass.simpleName
        failure = failure.cause
    }
    return reasons.distinct().joinToString(": ")
}

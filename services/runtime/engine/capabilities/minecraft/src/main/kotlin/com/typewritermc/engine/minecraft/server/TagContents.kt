package com.typewritermc.engine.minecraft.server

import com.typewritermc.types.TypewriterType

/**
 * What is in a tag, as a report holds it: the [tags] in it, and the [others] that none of those brings. The game has many
 * tags with the same thousand blocks in them, which a report says once. Read them with [members], and make them with [nested].
 */
@TypewriterType(id = TAG_CONTENTS_TYPE_ID)
data class TagContents<T : Any, K : Any>(
    val tags: Set<T>,
    val others: Set<K>,
)

/** Everything in each tag, also what another tag in it brings. */
fun <T : Any, K : Any> Map<T, TagContents<T, K>>.members(): Map<T, Set<K>> {
    val known = HashMap<T, Set<K>>()

    fun members(tag: T): Set<K> =
        known.getOrPut(tag) {
            val contents = getValue(tag)
            contents.tags.flatMapTo(LinkedHashSet(contents.others), ::members)
        }
    return keys.associateWith(::members)
}

/**
 * The contents of tags that have these members. A server only says everything that is in a tag, so which tags are in it
 * follows from that: one whose members it all has is as good as in it, whether the game put it there or not.
 */
fun <T : Any, K : Any> Map<T, Set<K>>.nested(): Map<T, TagContents<T, K>> {
    // Only a tag further on can be in one, so no two are in each other, and the largest leave the least to say.
    val largestFirst = entries.sortedByDescending { it.value.size }
    val contents =
        largestFirst.withIndex().associate { (index, entry) ->
            val (tag, all) = entry
            val left = LinkedHashSet(all)
            val inside = LinkedHashSet<T>()
            for ((other, theirs) in largestFirst.drop(index + 1)) {
                // A tag that brings one member says no less than that member does.
                if (left.size < 2) break
                if (theirs.count(left::contains) < 2 || !all.containsAll(theirs)) continue
                inside += other
                left -= theirs
            }
            tag to TagContents(inside, left)
        }
    return keys.associateWith(contents::getValue)
}

const val TAG_CONTENTS_TYPE_ID = "0904de29d60e4bc1a65ae6e573a11707"

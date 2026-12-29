package com.typewritermc.identity

import com.typewritermc.types.TypewriterType

/**
 * What tells one made thing from every other that was ever made, such as one party. A variable with a key of this type has
 * nothing until a change makes one, and Typewriter fills the key in.
 */
@TypewriterType(id = "c1d5a7e94b3f4f6e8a20b9d47e6c3f15")
data class Id(
    val value: String,
)

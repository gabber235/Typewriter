package com.typewritermc.formula

import com.typewritermc.types.Type
import com.typewritermc.types.TypewriterType

/**
 * A value a creator asks for by [name] and [type]: an input that every link into an entry fills in, or a key that says which
 * value of a variable is meant. Formulas read an input by its name and give a key by it. Only one of a type that can be null
 * may stay empty. What is stored remembers a parameter by its place in the list, so a creator can rename it.
 */
@TypewriterType(id = "c00e8cbbf29a47a6b271d281a2ea8249")
data class Parameter(
    val name: String,
    val type: Type,
)

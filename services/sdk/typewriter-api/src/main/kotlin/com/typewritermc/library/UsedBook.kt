package com.typewritermc.library

import com.typewritermc.identity.InstancePath
import com.typewritermc.types.TypewriterType

/**
 * One use of a reusable book, such as one gate of twelve, as a formula has it. Its [path] holds the ids of the uses it
 * stands in and its own as the last. [B] tells the uses of one book from those of another where a type is written.
 */
@TypewriterType(id = "c06b5fd1928e4a37b4e1f7038dca6529")
data class UsedBook<out B>(
    val path: InstancePath,
)

/** What an event about something in the book [title] calls the use it happened in, as `gate` for one about a Gate. */
fun nameOfUse(title: String): String = title.replaceFirstChar { it.lowercase() }

/** The type each reusable book gives beside itself, which only its own uses have as their [UsedBook] argument. */
const val BOOK_IN_USE: String = "InUse"

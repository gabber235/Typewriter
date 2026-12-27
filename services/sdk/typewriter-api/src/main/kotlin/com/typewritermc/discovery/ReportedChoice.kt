package com.typewritermc.discovery

import com.typewritermc.stored.ReportedChoices
import skirout.editor.v1.type_catalog.TypeDefinitionId

/**
 * What a creator picks of [type] by what servers say of [reported]: the reported values themselves, or with [source] the
 * values that hold one of them. What [source] does with a value may fail, as any code of an extension.
 */
class ReportedChoice internal constructor(
    val type: TypeDefinitionId,
    val reported: ReportedKey,
    private val source: ReportedChoices<*, *, *>? = null,
) {
    /** Whether a creator picks the reported values themselves. */
    val isKey: Boolean get() = source == null

    /** The reported value that [value] holds or is. */
    @Suppress("UNCHECKED_CAST")
    fun key(value: Any): Any = source?.let { (it.key as (Any) -> Any)(value) } ?: value

    /** The value to pick for the reported [key] alone. */
    @Suppress("UNCHECKED_CAST")
    fun plain(key: Any): Any = source?.let { (it.plain as (Any) -> Any)(key) } ?: key

    @Suppress("UNCHECKED_CAST")
    fun named(value: Any): String = source?.let { (it.named as (Any) -> String)(value) } ?: reported.named(value)

    /** The value a creator wrote as [text], or null when it is none or a creator cannot write one out. */
    fun written(text: String): Any? = if (source == null) reported.written(text) else runExtension({ source.written(text) }) { null }

    /** The values [text] leads to, given what each server that has a key says of it. */
    @Suppress("UNCHECKED_CAST")
    fun continued(
        text: String,
        facts: (Any) -> List<Any>,
    ): List<Any> = source?.let { (it.continued as (String, (Any) -> List<Any>) -> List<Any>)(text, facts) }.orEmpty()

    /** What a server says of [value] with the [fact] about its key, in words for a creator, or null when there is nothing to add. */
    @Suppress("UNCHECKED_CAST")
    fun describe(
        value: Any,
        fact: Any,
    ): String? = if (source == null) reported.describe(fact) else (source.describe as ((Any, Any) -> String?)?)?.invoke(value, fact)
}

package com.typewritermc.engine.minecraft.key

import kotlin.reflect.KClass

/**
 * One kind of namespaced key, as the companion of its value class. A key says which value is meant, never which servers
 * have it. The value class holds only the full spelling, so one value never has two keys, and [of] accepts the short
 * spelling Minecraft allows.
 *
 * An [open] kind can name something no server knows, such as a sound of a resource pack. A [tag] may be written with
 * the hash Minecraft puts before it.
 */
open class KeyKind<K : Any>(
    val label: String,
    private val example: String,
    private val create: (String) -> K,
    val open: Boolean = false,
    private val tag: Boolean = false,
) {
    private val article = if (label.first() in "aeiou") "an" else "a"

    /** What a formula writes after `minecraft` for this kind: its label without the `type` or `event` that says little there. */
    val literal: String =
        label
            .removeSuffix(" type")
            .removeSuffix(" event")
            .split(" ")
            .reduce { name, word -> name + word.replaceFirstChar(Char::uppercase) }

    /** The value class of these keys. */
    @Suppress("UNCHECKED_CAST") // A key of this kind is always exactly a K, since K is a value class.
    val type: KClass<K> get() = of(example)::class as KClass<K>

    /** The value [written] names, in the `minecraft` namespace when it gives none. */
    fun of(written: String): K {
        val name = if (tag) written.removePrefix("#") else written
        val key = if (':' in name) name else "minecraft:$name"
        require(FULL_KEY.matches(key)) {
            "`$written` is not $article $label key. Write one such as `$example`, in lower case."
        }
        return create(key)
    }

    /** Refuses every spelling of a key but the full one. The value class calls this for the key it is made with. */
    fun requireFull(key: String) = require(FULL_KEY.matches(key)) { "`$key` is not a full $label key such as `$example`." }

    override fun toString(): String = label
}

private val FULL_KEY = Regex("[a-z0-9_.-]+:[a-z0-9_./-]+")

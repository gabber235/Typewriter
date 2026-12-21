package com.typewritermc.events

import com.typewritermc.authoring.FieldPath
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.append
import com.typewritermc.authoring.item
import com.typewritermc.authoring.root
import com.typewritermc.elements.Entry
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ValuePath

/**
 * A record value inside an entry, as a handler or derive reads it: KSP generates one accessor per field of every record
 * type on `RecordScope<ThatRecord>`, so `spoken.minLines()` reads the `minLines` field of the `spoken` record of the
 * scope's entry. A `Var<T, C>` field reads as a plain `T`, with its context filled from the scope; a record field gives
 * the record's own scope one level deeper. Accessors are the only path to entry values.
 */
interface RecordScope<out T> {
    /** The entry scope this record sits in; every accessor reads through its entry reader. */
    val resourceScope: Values<*>

    /** Where this record sits inside the entry, from the entry's root. */
    val recordPath: ValuePath
}

/** A published resource at its root. Reads use the publication current when the leaf is called. */
interface Values<out R : Resource> : RecordScope<R> {
    val resource: ResourceIdentity<R>
    val subject: Identity?
    val context: Context

    /** The entry reader every accessor of this scope resolves through. */
    @GeneratedSdkApi
    val reader: ResourceReader

    override val resourceScope: Values<R> get() = this
    override val recordPath: ValuePath get() = ValuePath.root
}

/**
 * The entry reader: the one way an accessor reaches a value of a scope's entry, at a path from the entry's root of any
 * depth. The engine resolves a plain stored value, a `Var` (written or a formula evaluated for the scope) and a nested
 * record field; where a value is stored is the reader's own concern, never the accessor's or its caller's.
 */
interface ResourceReader {
    /**
     * The value at [path] in [scope]'s entry: a `Var` as its value for the scope, anything else as stored, and null
     * where nothing is stored. Throws when the value cannot be read, which fails the handler or derive reading it.
     */
    suspend fun read(
        scope: Values<*>,
        path: ValuePath,
    ): Any?

    /**
     * Whether [scope]'s entry stores a value at [path], without reading it: a tracked read of presence only changes when
     * a value appears or goes, not when the value itself changes.
     */
    suspend fun has(
        scope: Values<*>,
        path: ValuePath,
    ): Boolean

    /** The items of the list, set or map at [path] in [scope]'s entry, by their stable item identity, in stored order. */
    suspend fun items(
        scope: Values<*>,
        path: ValuePath,
    ): List<ItemId>
}

/**
 * A step a chain fired into, as its handler reads it: the [event] that triggered it and the chain's [context] that came
 * beside it, read through the engine's entry reader. The engine builds it when it runs a handler for the event, so every
 * Triggered can read its entry; the event itself carries neither the reader nor the context.
 */
class Triggered<out E : Entry>(
    val event: TriggeredEvent<E>,
    override val context: Context,
    @property:GeneratedSdkApi
    override val reader: ResourceReader,
) : Values<E> {
    override val resource: ResourceIdentity<E> get() = event.resource
    override val subject: Identity get() = event.identity

    override fun toString(): String = "Triggered(${event.entry.name}, $subject)"
}

/*
 * The primitives generated accessors compose: a field's path, and at any path below the scope's entry a value, its
 * presence, the paths of its items, or a record's own scope. An accessor nests them by the field's shape, so a list of
 * `Var`s reads each item as its value and a map of records gives each row's value its own scope.
 */

/** Where [field] of this record sits inside the entry. */
@GeneratedSdkApi
fun RecordScope<*>.pathOf(field: FieldPath): ValuePath = recordPath.append(field.path)

/** The value at [path] read through the entry reader: a `Var` as its value for the scope, anything else as stored. */
@GeneratedSdkApi
suspend fun <V> RecordScope<*>.readAt(path: ValuePath): V {
    @Suppress("UNCHECKED_CAST")
    return resourceScope.reader.read(resourceScope, path) as V
}

/** Whether the entry stores a value at [path]. */
@GeneratedSdkApi
suspend fun RecordScope<*>.hasAt(path: ValuePath): Boolean = resourceScope.reader.has(resourceScope, path)

/** The path of each item of the list, set or map at [path], in stored order; a map row's key and value sit below it. */
@GeneratedSdkApi
suspend fun RecordScope<*>.itemsAt(path: ValuePath): List<ValuePath> = resourceScope.reader.items(resourceScope, path).map(path::item)

/** The record at [path] as its own scope. */
@GeneratedSdkApi
fun <R> RecordScope<*>.recordAt(path: ValuePath): RecordScope<R> = RecordAt(resourceScope, path)

/** A record at [recordPath] inside the entry of [resourceScope]. Equal scopes read the same value. */
private data class RecordAt<out T>(
    override val resourceScope: Values<*>,
    override val recordPath: ValuePath,
) : RecordScope<T>

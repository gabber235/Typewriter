package com.typewritermc.events

import com.typewritermc.authoring.FieldPath
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.append
import com.typewritermc.authoring.item
import com.typewritermc.authoring.root
import com.typewritermc.configurations.ConfigurationSlot
import com.typewritermc.configurations.ConfigurationUse
import com.typewritermc.configurations.Configurations
import com.typewritermc.elements.Entry
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.Resource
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
    val recordRoot: RecordRoot

    /** Where this record sits inside the entry, from the entry's root. */
    val recordPath: ValuePath
}

/** A published resource at its root. Reads use the publication current when the leaf is called. */
interface Values<out R : Resource> :
    RecordScope<R>,
    RecordRoot {
    val resource: ResourceIdentity<R>
    val subject: Identity?
    val context: Context

    /** The entry reader every accessor of this scope resolves through. */
    @GeneratedSdkApi
    override val reader: ResourceReader

    override val recordRoot: Values<R> get() = this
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
        scope: RecordRoot,
        path: ValuePath,
    ): Any?

    /**
     * Whether [scope]'s entry stores a value at [path], without reading it: a tracked read of presence only changes when
     * a value appears or goes, not when the value itself changes.
     */
    suspend fun has(
        scope: RecordRoot,
        path: ValuePath,
    ): Boolean

    /** The items of the list, set or map at [path] in [scope]'s entry, by their stable item identity, in stored order. */
    suspend fun items(
        scope: RecordRoot,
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
) : ConfiguredValues<E> {
    override val resource: ResourceIdentity<E> get() = event.resource
    override val subject: Identity? get() = event.identity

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
    return recordRoot.reader.read(recordRoot, path) as V
}

/** Whether the entry stores a value at [path]. */
@GeneratedSdkApi
suspend fun RecordScope<*>.hasAt(path: ValuePath): Boolean = recordRoot.reader.has(recordRoot, path)

/** The path of each item of the list, set or map at [path], in stored order; a map row's key and value sit below it. */
@GeneratedSdkApi
suspend fun RecordScope<*>.itemsAt(path: ValuePath): List<ValuePath> = recordRoot.reader.items(recordRoot, path).map(path::item)

/** The record at [path] as its own scope. */
@GeneratedSdkApi
fun <R> RecordScope<*>.recordAt(path: ValuePath): RecordScope<R> = RecordAt(recordRoot, path)

/** A record at [recordPath] inside the entry of [recordRoot]. Equal scopes read the same value. */
private data class RecordAt<out T>(
    override val recordRoot: RecordRoot,
    override val recordPath: ValuePath,
) : RecordScope<T>

/** A generated accessor can start from an entry or a named configuration use. */
sealed interface RecordRoot {
    @GeneratedSdkApi
    val reader: ResourceReader
}

class ConfigurationRoot internal constructor(
    @property:GeneratedSdkApi override val reader: ResourceReader,
    val slot: ConfigurationSlot,
    val entry: Values<*>?,
) : RecordRoot

/**
 * An engine rule can follow the live publication. Maintained storage rules receive [Values]
 * because their inputs must be reproducible from the recorded transaction evidence.
 */
sealed interface ConfiguredValues<out R : Resource> : Values<R>

/** Follow a declared style on this resource, including future publications. */
@OptIn(GeneratedSdkApi::class)
fun <E : Resource, T> ConfiguredValues<E>.configuration(use: ConfigurationUse<E, T>): RecordScope<T> =
    RecordAt(ConfigurationRoot(reader, use, this), ValuePath.root)

/** Request this parameter on an occurrence rule to read named realm settings without an entry. */
class RealmSettings
    @GeneratedSdkApi
    constructor(
        private val reader: ResourceReader,
    ) {
        fun <T> configuration(use: ConfigurationUse<Configurations, T>): RecordScope<T> =
            RecordAt(ConfigurationRoot(reader, use, null), ValuePath.root)
    }

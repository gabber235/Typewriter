package com.typewritermc.realm.authoring

import com.typewritermc.authoring.AuthoredReads
import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.realm.catalog.code
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.enumCaseName
import com.typewritermc.types.fields
import com.typewritermc.types.items
import com.typewritermc.types.payload
import com.typewritermc.types.rows
import kotlinx.collections.immutable.PersistentMap
import kotlinx.collections.immutable.PersistentSet
import kotlinx.collections.immutable.mutate
import kotlinx.collections.immutable.persistentHashMapOf
import kotlinx.collections.immutable.persistentHashSetOf
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.atomic.AtomicReference

/** What a search compares of one resource, without case: its display [name], null when it has none, and its [content]. */
internal class SearchText(
    val name: String?,
    val content: String,
) {
    companion object {
        /** The text of something that is only a [name]. */
        fun named(name: String) = SearchText(name.searchWords().joinToString(" ").ifEmpty { null }, "")
    }
}

/** How a resource matches a search, the best match first. */
internal enum class SearchRank {
    /** The name is the search text. */
    EXACT_NAME,

    /** The name starts with the search text. */
    NAME_START,

    /** Every word is somewhere in the name. */
    NAME,

    /** At least one word is only in the content. */
    CONTENT,
}

/** One match of a search. Matches order by [rank], then name, a match without a name last; the reader breaks a tie by key. */
internal class SearchMatch(
    val rank: SearchRank,
    private val name: String?,
) : Comparable<SearchMatch> {
    override fun compareTo(other: SearchMatch): Int = ORDER.compare(this, other)

    private companion object {
        val ORDER = compareBy<SearchMatch> { it.rank }.thenBy(nullsLast()) { it.name }
    }
}

/**
 * The words an author searches for. A word is found anywhere in a text, also inside another word, and case never matters.
 */
internal class SearchQuery private constructor(
    private val words: List<String>,
) {
    private val text = words.joinToString(" ")

    /** How [candidate] matches, or null when one of the words is in neither its name nor its content. */
    fun match(candidate: SearchText): SearchMatch? {
        val name = candidate.name
        val rank =
            when {
                name == text -> SearchRank.EXACT_NAME
                name != null && name.startsWith(text) -> SearchRank.NAME_START
                name != null && words.all { it in name } -> SearchRank.NAME
                words.all { it in candidate.content || (name != null && it in name) } -> SearchRank.CONTENT
                else -> return null
            }
        return SearchMatch(rank, name)
    }

    companion object {
        /** The search for [text], or null when it holds no word and so asks for no search. */
        fun of(text: String): SearchQuery? = text.searchWords().takeIf { it.isNotEmpty() }?.let(::SearchQuery)
    }
}

/**
 * The search text of a view's resources, made when a search first needs it. A view made from another prepares only the
 * records it changed and shares the text of every other record with it.
 *
 * Text a view prepares never reaches the view it came from. A saved view keeps its text for every reader and every
 * working view over it; a working view's own text goes with that view.
 */
internal class PreparedText(
    private val resources: Map<ResourceId, AuthoringRecord>,
) {
    /** The text by resource; [open] are the resources whose name only a view can tell ([namesByCode]). */
    class Made(
        val texts: PersistentMap<ResourceId, SearchText>,
        val open: PersistentSet<ResourceId>,
    )

    private sealed interface State {
        /** Not made yet: [base]'s text with the [changed] records prepared again, or every record when there is no base. */
        class Pending(
            val base: PreparedText?,
            val changed: Set<ResourceId>,
        ) : State

        class Ready(
            val made: Made,
        ) : State
    }

    private val state = AtomicReference<State>(State.Pending(null, emptySet()))

    /** Whether many readers share this text, so what it prepares is worth keeping here for them. */
    @Volatile
    private var saved = false

    /** Makes this the text of the view that changed the [changed] records of [base]'s. Called before anything reads it. */
    fun follow(
        base: PreparedText,
        changed: Set<ResourceId>,
    ) = state.set(State.Pending(base, changed))

    /**
     * Marks this as the text of an installed view. It drops the views in between that nothing prepared, so commits nobody
     * searches after keep at most one earlier view's text and records alive. It prepares nothing and never waits.
     */
    fun install() {
        saved = true
        val pending = state.get() as? State.Pending ?: return
        val (base, changed) = pending.nearest { it.state.get() is State.Ready }
        // Only a search that made this text meanwhile changes the state, and then there is nothing left to drop.
        state.compareAndSet(pending, if (base == null) State.Pending(null, emptySet()) else State.Pending(base, changed))
    }

    /** This text, made on first need with [catalog], the code catalog of the view. */
    context(reads: AuthoredReads)
    fun made(catalog: AuthoringCatalogLease): Made {
        (state.get() as? State.Ready)?.let { return it.made }
        // Locks go from a view to its base only, and preparing never takes the view store's lock, so nothing waits in a circle.
        return synchronized(this) {
            when (val current = state.get()) {
                is State.Ready -> current.made
                is State.Pending -> prepare(current, catalog).also { state.set(State.Ready(it)) }
            }
        }
    }

    context(reads: AuthoredReads)
    private fun prepare(
        pending: State.Pending,
        catalog: AuthoringCatalogLease,
    ): Made {
        val (base, changed) = pending.nearest { it.saved || it.isWhole || it.state.get() is State.Ready }
        val start = base?.made(catalog) ?: Made(persistentHashMapOf(), persistentHashSetOf())
        val open = start.open.builder()
        val texts =
            start.texts.mutate { texts ->
                (if (base == null) resources.keys else changed).forEach { id ->
                    val record = resources[id]
                    open -= id
                    if (record == null) {
                        texts -= id
                        return@forEach
                    }
                    val named = catalog.namesByCode(id, record)
                    if (!named) open += id
                    texts[id] = SearchText(if (named) catalog.searchName(id, record) else null, authoredTerms(id, record).searchContent())
                }
            }
        return Made(texts, open.build())
    }

    /** Whether this prepares every record itself. */
    private val isWhole: Boolean get() = (state.get() as? State.Pending)?.base == null

    /** The nearest text under this one that [holds], and every record changed since it; no text when none does. */
    private fun State.Pending.nearest(holds: (PreparedText) -> Boolean): Pair<PreparedText?, Set<ResourceId>> {
        val since = HashSet(changed)
        var under = base
        while (under != null && !holds(under)) {
            // A text made meanwhile has no base to look under, and is itself the nearest.
            val next = under.state.get() as? State.Pending ?: break
            since += next.changed
            under = next.base
        }
        return under to since
    }
}

/** [AuthoringView.searchTexts], made from what this view shares with the view it came from. */
internal fun AuthoringView.prepareSearchTexts(): Map<ResourceId, SearchText> {
    val lease = catalog
    return with(CapturedAuthoringReads(this)) {
        val made = preparedText.made(lease.code)
        // Another resource can decide these names, so each view reads them for itself.
        made.texts.mutate { texts ->
            made.open.forEach { id ->
                texts[id] = SearchText(lease.searchName(id, resources.getValue(id)), texts.getValue(id).content)
            }
        }
    }
}

/**
 * Whether the code catalog alone completes the type of [record], so its display name depends on nothing but the record. A
 * type that content declares or completes can change with another resource, and the name goes with it.
 */
private fun AuthoringCatalogLease.namesByCode(
    id: ResourceId,
    record: AuthoringRecord,
): Boolean = (checked.typeOf(id, record.configuration) as? Resolution.Ready)?.value is ResourceType.Complete

context(reads: AuthoredReads)
private fun AuthoringCatalogLease.searchName(
    id: ResourceId,
    record: AuthoringRecord,
): String? =
    displays
        .label(id, record, checked)
        ?.searchWords()
        ?.joinToString(" ")
        ?.ifEmpty { null }

private val SPACES = Regex("[\\s\\p{Z}]+")

private fun String.searchWords(): List<String> = withoutCase().split(SPACES).filter(String::isNotEmpty)

private fun List<String>.searchContent(): String = joinToString(" ").withoutCase()

/** This text with its case removed character by character, so a part of it stays a part, on every machine alike. */
private fun String.withoutCase(): String {
    val text = this
    return buildString(length) {
        text.codePoints().forEach { appendCodePoint(Character.toLowerCase(Character.toUpperCase(it))) }
    }
}

/** What an author can search [record] by besides its name: its ID and every text, map key and enum case in it, each once. */
private fun authoredTerms(
    resource: ResourceId,
    record: AuthoringRecord,
): List<String> {
    val terms = linkedSetOf(resource.value)
    record.fields.forEach { it.value.collectText(terms) }
    return terms.toList()
}

private fun DataValue.collectText(target: MutableSet<String>) {
    val text = ownText()
    if (text != null) target += text else parts().forEach { it.collectText(target) }
}

/** The text this value is by itself, a text or the name of an enum case, or null when only its [parts] can hold text. */
private fun DataValue.ownText(): String? = (this as? DataValue.StringValueWrapper)?.value ?: enumCaseName()

/** The values directly inside this one, in their order; a map row gives its key and then its value. */
private fun DataValue.parts(): List<DataValue> =
    when (this) {
        is DataValue.NamedWrapper -> listOf(payload)
        is DataValue.RecordWrapper -> fields.map { it.value }
        is DataValue.ListValueWrapper -> items.map { it.value }
        is DataValue.SetValueWrapper -> items.map { it.value }
        is DataValue.MapValueWrapper -> rows.flatMap { listOf(it.key, it.value) }
        else -> emptyList()
    }

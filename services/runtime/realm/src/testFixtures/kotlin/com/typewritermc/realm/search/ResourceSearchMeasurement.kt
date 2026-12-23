package com.typewritermc.realm.search

import com.typewritermc.realm.authoring.AuthoringLease
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.SearchText
import com.typewritermc.realm.edit.at
import com.typewritermc.realm.operation.WorkingObservation
import com.typewritermc.realm.operation.operationObservation
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.liveHeapBytes
import com.typewritermc.realm.testing.shouldBeCommitted
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.withContext
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.random.Random
import kotlin.time.Duration
import kotlin.time.measureTimedValue

/*
 * The resource search measurement: ranked searches over every note of a realm that saves in memory. It measures and
 * prints; SeededRealmMeasurement asserts the gates on what it measures.
 */

/** The range of notes a search gave, how many it found in all, and how many texts its view does not share with the saved view. */
internal data class NoteAnswer(
    val range: List<String>,
    val total: Int,
    val prepared: Int,
)

/** One search, run once for each of [took]: every different answer it gave, and the one a full scan of the notes gives. */
internal data class SearchCost(
    val label: String,
    val expected: NoteAnswer,
    val answers: Set<NoteAnswer>,
    val took: List<Duration>,
) {
    override fun toString(): String =
        "$label: ${expected.total} found, median ${took.sorted()[took.size / 2]} of ${took.size}, slowest ${took.max()}"
}

/** What searches cost in a realm of [size] notes. */
internal data class NoteSearchCosts(
    val size: Int,
    /** The first search of the saved view, which prepares the text of every note. */
    val cold: SearchCost,
    /** The live heap the first search left behind while its view stays captured. */
    val retainedBytes: Long,
    /** The characters of every prepared name and content. */
    val characters: Long,
    val broad: SearchCost,
    val later: SearchCost,
    val oneLetter: SearchCost,
    val rare: SearchCost,
    val noMatch: SearchCost,
    val unsaved: SearchCost,
    /** The first search after a commit that changed one note. */
    val afterCommit: SearchCost,
    /** The searches of several readers at once, each with an unsaved edit of its own, right after a second such commit. */
    val together: List<SearchCost>,
    /** How many texts the saved view after each commit does not share with the view before both. */
    val preparedSinceCold: List<Int>,
) {
    val searches: List<SearchCost> get() = listOf(cold, broad, later, oneLetter, rare, noMatch, unsaved, afterCommit) + together
}

/**
 * Searches a realm of [size] notes on captured views: cold and again, with unsaved edits, after a commit and by several
 * readers at once. It returns numbers and the found ranges only, so nothing keeps the realm alive for the next
 * measurement. Prints each search.
 */
internal suspend fun measureNoteSearches(size: Int): NoteSearchCosts {
    val saved = seededNotes(size)
    val broad = search("the player")
    val rare = search("obsidian lantern")
    return RealmFixture.of(noteCatalog, saved.records()).use { realm ->
        realm.views.capture().use { lease ->
            fun cost(
                label: String,
                case: NoteSearchCase,
                runs: Int = RUNS,
            ) = lease.measured(AskedSearch("$size notes, $label", case, saved), runs).also(::println)

            val before = liveHeapBytes()
            val cold = cost("broad words, cold", broad, runs = 1)
            val retained = liveHeapBytes() - before
            val prepared = lease.root.searchTexts.values

            val renamedOnce = realm.renaming("note-1", saved)
            val (afterCommit, preparedOnce) =
                realm.views.capture().use { next ->
                    val asked = AskedSearch("$size notes, broad words after a commit", broad, renamedOnce)
                    next.measured(asked, runs = 1).also(::println) to next.root.preparedSince(lease.root)
                }
            val renamedTwice = realm.renaming("note-2", renamedOnce)
            val (together, preparedTwice) =
                realm.views.capture().use { next ->
                    next.readTogether(size, broad, renamedTwice) to next.root.preparedSince(lease.root)
                }

            NoteSearchCosts(
                size = size,
                cold = cold,
                retainedBytes = retained,
                characters = prepared.sumOf { it.characters.toLong() },
                broad = cost("broad words", broad),
                later = cost("a later range of broad words", broad.copy(from = size / 2)),
                oneLetter = cost("one letter", search("e")),
                rare = cost("rare words", rare),
                noMatch = cost("no match", search("the zeppelin")),
                unsaved = cost("rare words with unsaved edits", rare.copy(edited = unsavedNotes, removed = removedNotes)),
                afterCommit = afterCommit,
                together = together,
                preparedSinceCold = listOf(preparedOnce, preparedTwice),
            ).also { println("$size notes keep $retained bytes of prepared text for ${it.characters} characters") }
        }
    }
}

/** The notes the rare search finds, one for each rank and the best first, while their IDs run the other way. */
internal val RARE_NOTES = listOf("rare-d", "rare-c", "rare-b", "rare-a")

/** Unsaved edits of the measurement: saved notes and new ones that the rare search now finds, and notes that are gone. */
private val unsavedNotes =
    ((10 until 25).map { "note-$it" } + (0 until 5).map { "new-$it" })
        .associateWith { Note("Obsidian Lantern Draft $it", "Not saved yet.") }
private val removedNotes = setOf("rare-d") + (100 until 104).map { "note-$it" }

/** How often each search of a prepared view runs, how many readers search at once, and how many notes a range asks for. */
private const val RUNS = 9
private const val READERS = 8
private const val RANGE = 50

private fun search(query: String) =
    NoteSearchCase(edited = emptyMap(), removed = emptySet(), query = query, questsOnly = false, from = 0, limit = RANGE)

/** A search with the answer a full scan of the [saved] notes gives, scanned here so no measured time holds it. */
private class AskedSearch(
    val label: String,
    val case: NoteSearchCase,
    saved: Map<String, Note>,
) {
    val expected = case.scan(saved).let { NoteAnswer(it.drop(case.from).take(case.limit), it.size, prepared = case.edited.size) }
}

/** Runs [asked] [runs] times, each on a working view of its own when it has unsaved edits, as every request makes one. */
private fun AuthoringLease.measured(
    asked: AskedSearch,
    runs: Int,
): SearchCost {
    val case = asked.case
    val answers = linkedSetOf<NoteAnswer>()
    val took =
        (0 until runs).map {
            val (searched, time) =
                measureTimedValue {
                    val view = if (case.edited.isEmpty() && case.removed.isEmpty()) root else editing(case)
                    view to view.searchResources(case.search)
                }
            val (view, found) = searched
            answers += NoteAnswer(found.hits.map { it.resource.value }, found.total, view.preparedSince(root))
            time
        }
    return SearchCost(asked.label, asked.expected, answers, took)
}

private fun AuthoringLease.editing(case: NoteSearchCase): AuthoringView =
    operationObservation(
        WorkingObservation(root.observationId, case.edited.records(), case.removed.mapTo(linkedSetOf()) { ResourceId(value = it) }),
    )

/** How many texts this view does not share with [earlier]. */
private fun AuthoringView.preparedSince(earlier: AuthoringView): Int {
    val before = earlier.searchTexts
    return searchTexts.count { (id, text) -> before[id] !== text }
}

private val SearchText.characters: Int get() = content.length + (name?.length ?: 0)

/** Readers that all start on a view nobody searched yet, each looking for its own unsaved note and then for [broad] words. */
private suspend fun AuthoringLease.readTogether(
    size: Int,
    broad: NoteSearchCase,
    saved: Map<String, Note>,
): List<SearchCost> {
    val readers =
        (0 until READERS).map { reader ->
            val edited = mapOf("note-${30 + reader}" to Note("Private Draft $reader", "Only the player of reader $reader sees this."))
            listOf(
                AskedSearch("$size notes, own draft of reader $reader of $READERS", search("private draft").copy(edited = edited), saved),
                AskedSearch("$size notes, broad words of reader $reader of $READERS", broad.copy(edited = edited), saved),
            )
        }
    val costs = withContext(Dispatchers.Default) { readers.map { asked -> async { asked.map { measured(it, RUNS) } } }.awaitAll() }
    return costs.flatten().onEach(::println)
}

/** Commits a new title for [note] and gives the [saved] notes with it. */
private suspend fun RealmFixture.renaming(
    note: String,
    saved: Map<String, Note>,
): Map<String, Note> {
    val title = "Renamed $note"
    val edit = EditIntent.createSetValue(at = at(ResourceId(value = note), "title"), value = DataValue.StringValueWrapper(title))
    commit(edit).shouldBeCommitted()
    return saved + (note to saved.getValue(note).copy(title = title))
}

/**
 * [size] notes with titles and a few sentences as an author writes them, the same on every run, and the [RARE_NOTES]
 * among them. Some have no title yet and some no text.
 */
private fun seededNotes(size: Int): Map<String, Note> {
    val random = Random(651)
    val rare =
        mapOf(
            "rare-d" to Note("Obsidian Lantern"),
            "rare-c" to Note("Obsidian Lantern Keeper"),
            "rare-b" to Note("Lantern of Obsidian"),
            "rare-a" to Note("Night Watch", "Someone left an obsidian lantern at the gate."),
        )
    return rare + (0 until size - rare.size).associate { "note-$it" to random.seededNote(it) }
}

private fun Random.seededNote(index: Int) =
    Note(
        title = if (index % 25 == 0) null else "${QUALITIES.random(this)} ${THINGS.random(this)} of the ${PEOPLE.random(this)}",
        text = if (index % 20 == 0) "" else List(4) { sentence() }.joinToString(" "),
        quest = index % 3 == 0,
    )

private fun Random.sentence() =
    "The ${PEOPLE.random(this)} asks the player to ${DEEDS.random(this)} the ${THINGS.random(this)} near the ${PLACES.random(this)}."

private val QUALITIES = listOf("Broken", "Emerald", "Forgotten", "Golden", "Hidden", "Last", "Silent", "Stolen")
private val THINGS = listOf("Amulet", "Bridge", "Crown", "Dragon", "Letter", "Oath", "Relic", "Sword")
private val PEOPLE = listOf("Blacksmith", "Captain", "Farmer", "Hermit", "King", "Merchant", "Miller", "Player")
private val DEEDS = listOf("bring back", "bury", "follow", "guard", "repair", "search for", "steal", "trade")
private val PLACES = listOf("castle", "cave", "forest", "harbour", "mill", "mountain", "swamp", "village")

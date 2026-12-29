package com.typewritermc.realm.search

import com.typewritermc.authoring.of
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.namedBy
import com.typewritermc.testkit.definitions
import com.typewritermc.types.named
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.template
import io.kotest.property.Arb
import io.kotest.property.PropTestConfig
import io.kotest.property.arbitrary.arbitrary
import skirout.editor.v1.collection.ResourceFilter
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.random.Random

internal val NOTE = definition("note")
internal val QUEST_NOTE = definition("quest_note")
private val BODY = definition("note_body")

/** Notes named by their title, whose text sits one record deep, and quest notes, which are notes. */
internal val noteCatalog =
    DefinitionCatalog(
        definitions {
            record(BODY) { field("text", ScalarKind.TEXT.template) }
            record(NOTE, form = RecordForm.OPEN) {
                field("title", ScalarKind.TEXT.template)
                field("body", BODY.template())
            }
            record(QUEST_NOTE, parents = listOf(NOTE.namedTemplate()))
        },
        displays = namedBy("title"),
    )

/** What a note holds; an author has not filled in a null [title] yet. */
internal data class Note(
    val title: String?,
    val text: String = "",
    val quest: Boolean = false,
) {
    val record: AuthoringRecord
        get() =
            AuthoringRecord.of(
                TypeSelection.of((if (quest) QUEST_NOTE else NOTE).namedUse()),
                mapOf(
                    "title" to (title?.let(DataValue::StringValueWrapper) ?: DataValue.UNFILLED),
                    "body" to DataValue.named(BODY.namedUse(), DataValue.record("text" to DataValue.StringValueWrapper(text))),
                ),
            )
}

internal fun Map<String, Note>.records(): Map<ResourceId, AuthoringRecord> =
    entries.associate { (id, note) -> ResourceId(value = id) to note.record }

/** Unsaved edits over saved notes, and one search of the notes they leave. */
internal data class NoteSearchCase(
    val edited: Map<String, Note>,
    val removed: Set<String>,
    val query: String,
    val questsOnly: Boolean,
    val from: Int,
    val limit: Int,
) {
    fun searchIn(view: AuthoringView): ResourceSearchRange {
        val quests = if (questsOnly) view.resourcesMatching(ResourceFilter.TypeWrapper(QUEST_NOTE)) else null
        return view.searchResources(ResourceSearch(query = query, among = quests, from = from, limit = limit))
    }

    /** The notes this search finds of [saved], ranked by comparing every note without the realm. */
    fun scan(saved: Map<String, Note>): List<String> {
        val wanted = query.lowercase()
        val words = wanted.split(" ").filter(String::isNotEmpty)
        val ranked =
            (saved + edited - removed).filterValues { it.quest || !questsOnly }.mapNotNull { (id, note) ->
                val name = note.title?.lowercase()
                val everything = "$id ${name.orEmpty()} ${note.text.lowercase()}"
                val rank =
                    when {
                        words.isEmpty() -> return@mapNotNull Triple(0, "", id)
                        name == wanted -> 0
                        name != null && name.startsWith(wanted) -> 1
                        name != null && words.all(name::contains) -> 2
                        words.all(everything::contains) -> 3
                        else -> return@mapNotNull null
                    }
                // No title sorts behind every title.
                Triple(rank, name ?: "￿", id)
            }
        return ranked.sortedWith(compareBy({ it.first }, { it.second }, { it.third })).map { it.third }
    }
}

/** Fixed seed and count, so every run replays the same searches; change them only on purpose. */
internal val noteSearchConfig = PropTestConfig(seed = 2_208_514_663L, iterations = 300)

/** Titles repeat and share words, so ranks tie and names decide, and some names tie too. */
internal fun Random.note() =
    Note(
        title = listOf(null, "Dragon", "dragon", "Dragon Slayer", "Red Dragon", "Dragon of the Red Keep", "Goblin", "Écu")[nextInt(8)],
        text = listOf("", "guards the red keep", "a DRAGON hoard", "écu")[nextInt(4)],
        quest = nextInt(3) == 0,
    )

internal fun noteSearches(saved: Map<String, Note>): Arb<NoteSearchCase> =
    arbitrary { source ->
        val random = source.random
        val removed = saved.keys.filter { random.nextInt(4) == 0 }.toSet()
        val edited = (saved.keys - removed + setOf("new-1", "new-2", "new-3")).filter { random.nextInt(3) == 0 }
        NoteSearchCase(
            edited = edited.associateWith { random.note() },
            removed = removed,
            query =
                listOf(
                    "",
                    "dragon",
                    "DRAGON",
                    "red dragon",
                    "Dragon Slay",
                    "rag",
                    "keep dragon",
                    "ÉCU",
                    "new-",
                    "nothing",
                )[random.nextInt(10)],
            questsOnly = random.nextInt(3) == 0,
            from = random.nextInt(4),
            limit = random.nextInt(1, 10),
        )
    }

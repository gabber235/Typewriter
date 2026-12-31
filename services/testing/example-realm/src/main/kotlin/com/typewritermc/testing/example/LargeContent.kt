package com.typewritermc.testing.example

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.HierarchyPath
import com.typewritermc.engine.events.Triggerable
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.chapter
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.extensions.basic.entries.sequence.actions.WeightedLink
import com.typewritermc.extensions.basic.entries.sequence.actions.links
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.randomGateEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.triggers
import com.typewritermc.extensions.basic.events.PlayerJoin
import com.typewritermc.extensions.basic.events.PlayerJoinDefinition
import com.typewritermc.formula.Var
import com.typewritermc.library.book
import com.typewritermc.library.color
import com.typewritermc.library.icon
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.tag
import com.typewritermc.library.taxonomy
import com.typewritermc.library.title
import com.typewritermc.setup.Setup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.SetupList
import com.typewritermc.setup.setup
import com.typewritermc.types.Color
import com.typewritermc.types.Icon
import com.typewritermc.types.use

/** The most answers of one conversation, each a row of the graph. */
private const val ANSWERS = 3

private val ACTS =
    listOf(
        "Act 1 The drowned coast",
        "Act 2 The hills that burned for forty days",
        "Act 3 The long winter",
    )

private val LANDS =
    listOf(
        "Harbour lands",
        "The old forest",
        "Salt marshes",
        "Highlands",
        "The city below the city",
        "Desert road",
    )

private val PLACES =
    listOf(
        "Northern gate",
        "Upper town",
        "Street of the glass blowers",
        "The house with the green door",
        "Cellar",
        "Hidden passage behind the wine racks",
    )

private val JOBS =
    listOf(
        "Find",
        "Return",
        "Guard",
        "Repair",
        "Ask about",
        "Steal back",
        "Follow the trail of",
        "Tell the council about",
        "Bury",
        "Trade everything you own for",
        "Wait beside",
        "Decide what happens to",
    )

private val THINGS =
    listOf(
        "the bell",
        "the lantern of the last keeper",
        "a map nobody can read",
        "the baker's missing daughter",
        "three silver keys",
        "the wolf that does not howl",
        "the letter from the other side of the sea",
        "the broken bridge",
        "the captain's log",
        "a jar of moonlight",
        "the king's second crown",
        "the seed of the first tree",
        "the song without an ending",
        "the stranger at the inn",
        "the stolen anchor of the ship that was never supposed to leave the harbour",
        "the well",
        "the clock tower",
        "the forgotten name",
        "the glass violin",
        "the last ember",
        "the river gate",
        "the blind cartographer",
        "the salt crown",
        "the empty throne",
        "the winter market",
        "the red sail",
    )

private val PEOPLE =
    listOf(
        "harbour_master",
        "fish_trader",
        "night_guard",
        "old_sailor",
        "baker",
        "pickpocket",
        "apothecary",
        "street_singer",
        "lamp_lighter",
        "retired_captain_of_the_royal_fleet",
    )

private val TALK = listOf("greets", "explains", "jokes", "warns", "refuses", "whispers", "remembers_the_storm")

private val LINES =
    listOf(
        "You are new here. Keep your purse close.",
        "The tide took the lower docks again last night.",
        "I sell fish, not secrets.",
        "Come back when the lamps are lit.",
        "My father built that wall, and his father tore down the one before it.",
        "Nobody goes past the northern gate after dark. Nobody who comes back, anyway.",
        "Hm.",
    )

private val TOPICS =
    listOf(
        "Main story",
        "Side quest",
        "Tutorial",
        "Harbour",
        "City",
        "Forest",
        "Combat",
        "Needs a second look before the winter event goes live",
        "Economy",
        "Dialogue",
        "Cutscene",
        "Boss",
        "Daily",
        "Weekly",
        "Seasonal",
        "Winter",
        "Summer",
        "Finished",
        "Draft",
        "Old",
        "Music",
        "Voice acting recorded",
        "Translated",
        "Ideas",
    )

private val SIDE_BOOKS =
    listOf(
        "Tutorial island",
        "The winter market",
        "Fishing",
        "Guild halls",
        "Dragons of the northern ridge",
        "A",
        "Daily quests",
        "The museum of things that washed ashore after the great storm",
        "Arena",
        "Housing",
        "Pets and companions",
        "The baker's apprentice",
        "Underground",
        "Letters home",
        "Festival of lanterns",
        "Shops",
        "Mining",
        "The clock tower",
        "Bounties",
        "Sky islands",
        "Weather",
        "Ghost ship",
        "Test book, please do not delete",
        "Archive",
    )

private val ICONS =
    listOf(
        "material-symbols:sailing",
        "material-symbols:storefront",
        "material-symbols:forest",
        "material-symbols:castle",
        "material-symbols:pets",
        "material-symbols:music-note",
        "material-symbols:explore",
    )

private val COLORS = listOf(0xff1565c0u, 0xffef6c00u, 0xff2e7d32u, 0xff6a1b9au, 0xffc62828u, 0xff00897bu, 0xfff9a825u)

/** The chapter of every page below the first three: each land goes one place deeper than the one before, up to eight. */
private val chapters: List<String> =
    ACTS.flatMapIndexed { act, name ->
        LANDS.flatMapIndexed { land, place ->
            val path = listOf(name, place) + PLACES.take((act * LANDS.size + land) % (PLACES.size + 1))
            path.indices.flatMap { depth -> List(3) { path.take(depth + 1).joinToString(".") } }
        }
    }

/**
 * A server a team has built for years: one story of hundreds of pages in chapters up to eight deep, whose first pages hold
 * 5, 40 and 300 elements, beside two dozen smaller books, with the long names such a server collects.
 */
val largeContent: Setup<*> =
    setup("large") {
        val tags =
            taxonomy {
                TOPICS.mapIndexed { index, topic ->
                    tags.tag("topic-$index") {
                        placement = GraphPlacement(x = index % 6 * 5, y = index / 6 * 3, width = 4)
                        name(topic)
                        color(Color(COLORS[index % COLORS.size]))
                        handle
                    }
                }
            }
        library {
            books.book("chronicle") {
                title("The complete chronicle of the drowned kingdom and everyone who tried to raise it again")
                icon(Icon.Iconify("material-symbols:menu-book"))
                color(Color(COLORS[0]))
                this.tags = tags.take(8).toSet()
                pages.sequencePage("small") {
                    name("A quiet morning")
                    elements.conversation(0, size = 5)
                }
                pages.sequencePage("medium") {
                    name("The harbour master explains the tides")
                    repeat(4) { elements.conversation(it, size = 10) }
                }
                pages.sequencePage("large") {
                    name("Market square, where every trader, thief and guard of the city can be talked to")
                    repeat(20) { elements.conversation(it, size = 15) }
                }
                chapters.forEachIndexed { index, chapter ->
                    pages.sequencePage("page-$index") {
                        name("${JOBS[index % JOBS.size]} ${THINGS[index / JOBS.size % THINGS.size]}")
                        chapter(HierarchyPath(chapter))
                        if (index % 5 == 0) elements.conversation(index, size = 3)
                    }
                }
            }
            SIDE_BOOKS.forEachIndexed { index, book ->
                books.book("side-$index") {
                    title(book)
                    icon(Icon.Iconify(ICONS[index % ICONS.size]))
                    color(Color(COLORS[index % COLORS.size]))
                    this.tags = List(index % 4) { tags[(index * 5 + it * 7) % tags.size] }.toSet()
                    repeat(index % 7) { page ->
                        pages.sequencePage("page-$page") {
                            name("${JOBS[(index + page) % JOBS.size]} ${THINGS[index % THINGS.size]}")
                        }
                    }
                }
            }
        }
    }

/**
 * Someone who greets a player and answers in one of a few ways: [size] elements in rows of their own, below those of the
 * conversations before the one at [index].
 */
private fun SetupList<SequenceEntry>.conversation(
    index: Int,
    size: Int,
) {
    val speaker = PEOPLE[index % PEOPLE.size]
    val top = index * (ANSWERS * 3 + 1)
    val answers =
        List(size - 2) { it }
            .groupBy { it % ANSWERS }
            .map { (row, steps) ->
                steps
                    .sortedDescending()
                    .fold(emptyList<SetupHandle<Triggerable>>()) { next, step ->
                        val said =
                            simpleMessageActionEntry("said-$index-$step") {
                                placement = GraphPlacement(x = 10 + step / ANSWERS * 5, y = top + row * 3, width = 4)
                                name("${speaker}_${TALK[step % TALK.size]}_${step + 1}")
                                triggers(next.map { linkTo(it) })
                                message(Var.Value(LINES[(index + step) % LINES.size]))
                                handle
                            }
                        listOf(said)
                    }.single()
            }
    val choice =
        randomGateEntry("choice-$index") {
            placement = GraphPlacement(x = 5, y = top, width = 4)
            name("${speaker}_picks_an_answer")
            links(answers.mapIndexed { row, answer -> WeightedLink(linkTo(answer), row + 1) })
            handle
        }
    eventEntry<PlayerJoin>("met-$index", PlayerJoinDefinition.id.use()) {
        placement = GraphPlacement(x = 0, y = top, width = 4)
        name("meets_$speaker")
        triggers(listOf(linkTo(choice)))
    }
}

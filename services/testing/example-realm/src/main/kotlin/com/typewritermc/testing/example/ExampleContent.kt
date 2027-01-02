package com.typewritermc.testing.example

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.HierarchyPath
import com.typewritermc.authoring.patch
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.configurations.configurationSet
import com.typewritermc.configurations.configurations
import com.typewritermc.configurations.imports
import com.typewritermc.configurations.name
import com.typewritermc.configurations.scope
import com.typewritermc.configurations.values
import com.typewritermc.elements.area
import com.typewritermc.elements.color
import com.typewritermc.elements.name
import com.typewritermc.elements.note
import com.typewritermc.elements.text
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.pages.chapter
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.scenePage
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.variable
import com.typewritermc.events.Priority
import com.typewritermc.events.PriorityDefinition
import com.typewritermc.events.priority
import com.typewritermc.extensions.basic.entries.sequence.actions.MessageStyle
import com.typewritermc.extensions.basic.entries.sequence.actions.MessageStyleDefinition
import com.typewritermc.extensions.basic.entries.sequence.actions.WeightedLink
import com.typewritermc.extensions.basic.entries.sequence.actions.changes
import com.typewritermc.extensions.basic.entries.sequence.actions.links
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.prefix
import com.typewritermc.extensions.basic.entries.sequence.actions.randomGateEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.triggers
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerChatDefinition
import com.typewritermc.extensions.basic.events.PlayerJoin
import com.typewritermc.extensions.basic.events.PlayerJoinDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.library.BOOK_TAGS_RELATION_ID
import com.typewritermc.library.BookImport
import com.typewritermc.library.Imports
import com.typewritermc.library.TAG_PARENTS_RELATION_ID
import com.typewritermc.library.book
import com.typewritermc.library.color
import com.typewritermc.library.icon
import com.typewritermc.library.imports
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.tag
import com.typewritermc.library.taxonomy
import com.typewritermc.library.title
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.searches.Filter
import com.typewritermc.searches.filter
import com.typewritermc.searches.name
import com.typewritermc.searches.savedSearch
import com.typewritermc.searches.savedSearches
import com.typewritermc.setup.Setup
import com.typewritermc.setup.setup
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.Color
import com.typewritermc.types.Icon
import com.typewritermc.types.Ref
import com.typewritermc.types.integerScalar
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.IntegerWidth

internal val wholeNumber = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use

/**
 * A harbour town a creator is building: its tags, a main story with a wallet and a first quest, two smaller books, a
 * workshop with one of everything else a creator can make, and a book that is used twice.
 */
val exampleContent: Setup<*> =
    setup("example") {
        val tags =
            taxonomy {
                val world =
                    tags.tag("world") {
                        placement = GraphPlacement(x = 2, y = 0, width = 4)
                        name("World")
                        color(Color(0xff00897bu))
                        handle
                    }
                val harbour =
                    tags.tag("harbour") {
                        placement = GraphPlacement(x = 2, y = 3, width = 4)
                        name("Harbour")
                        color(Color(0xff1e88e5u))
                        parents = setOf(world)
                        handle
                    }
                val quest =
                    tags.tag("quest") {
                        placement = GraphPlacement(x = 7, y = 0, width = 4)
                        name("Quest")
                        color(Color(0xfff9a825u))
                        handle
                    }
                Triple(world, harbour, quest)
            }
        val (world, harbour, quest) = tags
        val (story, market, workshop) =
            library {
                val story =
                    books.book("main-story") {
                        title("The drowned lighthouse")
                        icon(Icon.Iconify("material-symbols:sailing"))
                        color(Color(0xff1565c0u))
                        this.tags = setOf(harbour, quest)
                        val wallet =
                            pages.staticPage("wallet") {
                                name("Wallet")
                                chapter(HierarchyPath("Shared.Economy"))
                                val coins =
                                    elements.variable<Protagonist, Int>("coins", ProtagonistDefinition.id.use(), wholeNumber) {
                                        placement = GraphPlacement(x = 0, y = 0, width = 4)
                                        name("coins")
                                        keys(perPlayer)
                                        holds(oneValue(wholeNumber, Var.Value(25)))
                                        handle
                                    }
                                val reward =
                                    elements.definition<Int>("reward", wholeNumber) {
                                        placement = GraphPlacement(x = 5, y = 0, width = 4)
                                        name("keeper_reward")
                                        value(Var.Value(40))
                                        handle
                                    }
                                mapOf("coins" to coins.id.toSkir(), "keeper_reward" to reward.id.toSkir())
                            }
                        pages.sequencePage("arrival") {
                            name("Arrival at the quay")
                            chapter(HierarchyPath("Act 1.The harbour"))
                            val hint =
                                elements.simpleMessageActionEntry("hint") {
                                    placement = GraphPlacement(x = 20, y = 2, width = 4)
                                    name("ask_about_the_light")
                                    triggers(emptyList())
                                    message(Var.Value("Ask the keeper why the light went out."))
                                    handle
                                }
                            val calm =
                                elements.simpleMessageActionEntry("calm") {
                                    placement = GraphPlacement(x = 15, y = 0, width = 4)
                                    name("calm_sea")
                                    triggers(listOf(linkTo(hint)))
                                    message(Var.Value("The sea is calm tonight. Too calm."))
                                    handle
                                }
                            val storm =
                                elements.simpleMessageActionEntry("storm") {
                                    placement = GraphPlacement(x = 15, y = 4, width = 4)
                                    name("storm_warning")
                                    triggers(listOf(linkTo(hint)))
                                    message(Var.Value("Black clouds gather behind the lighthouse."))
                                    handle
                                }
                            val weather =
                                elements.randomGateEntry("weather") {
                                    placement = GraphPlacement(x = 10, y = 2, width = 4)
                                    name("weather")
                                    links(listOf(WeightedLink(linkTo(calm), 3), WeightedLink(linkTo(storm), 1)))
                                    handle
                                }
                            val welcome =
                                elements.simpleMessageActionEntry("welcome") {
                                    placement = GraphPlacement(x = 5, y = 2, width = 4)
                                    name("welcome")
                                    triggers(listOf(linkTo(weather)))
                                    message(Var.Computed(boundFormula("\"Welcome ashore. You carry \${coins} coins.\"", wallet)))
                                    handle
                                }
                            elements.eventEntry<PlayerJoin>("joined", PlayerJoinDefinition.id.use()) {
                                placement = GraphPlacement(x = 0, y = 2, width = 4)
                                name("steps_ashore")
                                triggers(listOf(linkTo(welcome)))
                            }
                            elements.area("weather_area") {
                                placement = GraphPlacement(x = 9, y = -1, width = 11, height = 7)
                                name("The sea sets the mood")
                                color(Color(0xff2196f3u))
                            }
                            elements.note("builders") {
                                placement = GraphPlacement(x = 0, y = 5, width = 6, height = 4)
                                text(
                                    "## Ask the builders first\nThe pier is still being moved. Once it stands:\n" +
                                        "- check **both** spawn points\n- greet people *after* the title",
                                )
                            }
                            elements.note("storm_music") {
                                placement = GraphPlacement(x = 21, y = 4, width = 5, height = 3)
                                text("The storm wants its own music. **Thunder** alone is too thin.")
                                color(Color(0xff4caf50u))
                            }
                        }
                        pages.sequencePage("keeper") {
                            name("The keeper's request")
                            chapter(HierarchyPath("Act 1.The harbour.The lighthouse"))
                            val thanks =
                                elements.simpleMessageActionEntry("thanks") {
                                    placement = GraphPlacement(x = 10, y = 0, width = 4)
                                    name("keeper_thanks")
                                    triggers(emptyList())
                                    message(Var.Computed(boundFormula("\"Here, \${keeper_reward} coins for your trouble.\"", wallet)))
                                    handle
                                }
                            val paid =
                                elements.simpleActionEntry("paid") {
                                    placement = GraphPlacement(x = 5, y = 0, width = 4)
                                    name("pay_reward")
                                    triggers(listOf(linkTo(thanks)))
                                    changes(Var.Computed(boundFormula("coins += keeper_reward", wallet)))
                                    handle
                                }
                            elements.eventEntry<PlayerChat>("lit", PlayerChatDefinition.id.use()) {
                                placement = GraphPlacement(x = 0, y = 0, width = 4)
                                name("says_the_light_burns")
                                condition(Var.Computed(Formula("event.message.contains(\"light\")")))
                                triggers(listOf(linkTo(paid)))
                            }
                        }
                        pages.manifestPage("people") {
                            name("People of the harbour")
                            chapter(HierarchyPath("Shared"))
                        }
                        pages.scenePage("lamp") {
                            name("The lamp goes out")
                            chapter(HierarchyPath("Act 1.The harbour.The lighthouse"))
                        }
                        handle
                    }
                val market =
                    books.book("market") {
                        title("Market days")
                        icon(Icon.Iconify("material-symbols:storefront"))
                        color(Color(0xffef6c00u))
                        this.tags = setOf(harbour)
                        pages.sequencePage("opening") {
                            name("The bell rings")
                        }
                        handle
                    }
                val workshop = books.workshop()
                books.book("wilds") {
                    title("Beyond the walls")
                    icon(Icon.Iconify("material-symbols:forest"))
                    color(Color(0xff2e7d32u))
                    this.tags = setOf(world)
                    imports(
                        Imports(
                            books = listOf(BookImport(Ref(workshop.id), shortName = "shop")),
                            tags = setOf(Ref(world.id)),
                            excludedBooks = setOf(Ref(market.id)),
                        ),
                    )
                }
                books.tollGates()
                Triple(story, market, workshop)
            }
        configurations {
            sets.configurationSet<MessageStyle>("story-chat", MessageStyleDefinition.id.use()) {
                name("Local override")
                scope(ConfigurationScope.Managed(Ref(story.id)))
                values(MessageStyleDefinition.patch { prefix(Var.Value("[Lighthouse] ")) })
            }
            sets.configurationSet<MessageStyle>("chat", MessageStyleDefinition.id.use()) {
                name("Harbour chat")
                scope(ConfigurationScope.Realm)
                values(MessageStyleDefinition.patch { prefix(Var.Value("[Harbour] ")) })
            }
            sets.configurationSet<MessageStyle>("market-chat", MessageStyleDefinition.id.use()) {
                name("Market voices")
                scope(ConfigurationScope.Targeted(setOf(Ref(market.id), Ref(workshop.id))))
                imports(Imports(books = listOf(BookImport(Ref(market.id)), BookImport(Ref(workshop.id)))))
                values(MessageStyleDefinition.patch { prefix(Var.Value("[Market] ")) })
            }
            sets.configurationSet<Priority>("festival", PriorityDefinition.id.use()) {
                name("Festival first")
                scope(ConfigurationScope.Targeted(setOf(Ref(market.id))))
                imports(Imports(books = listOf(BookImport(Ref(market.id)))))
                values(PriorityDefinition.patch { priority(10) })
            }
        }
        savedSearches {
            searches.savedSearch("harbour-stories") {
                name("Harbour stories")
                filter(
                    Filter.Linked(
                        Ref(harbour.id),
                        ends = listOf("$BOOK_TAGS_RELATION_ID:first"),
                        through = listOf("$TAG_PARENTS_RELATION_ID:first"),
                    ),
                )
            }
        }
    }

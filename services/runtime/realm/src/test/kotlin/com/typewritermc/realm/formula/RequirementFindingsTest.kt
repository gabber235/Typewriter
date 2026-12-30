package com.typewritermc.realm.formula

import com.typewritermc.engine.audiences.criterion
import com.typewritermc.engine.audiences.formulaAudienceEntry
import com.typewritermc.engine.audiences.name
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.requirements
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.variable
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.realm.authoring.readNow
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.booleanUse
import com.typewritermc.realm.testing.computed
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.refTo
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.stored.Requirement
import com.typewritermc.stored.RequirementScope
import com.typewritermc.testing.routes.FixtureContextEntryDefinition
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.functionUse
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.kernel.v1.resource_id.ResourceId

private fun rule(
    condition: String,
    message: Var<String, RequirementScope<Int>> = Var.Value(""),
) = listOf(Requirement<Int>(Var.Computed(Formula(condition)), message))

private fun RealmFixture.problems(resource: ResourceId) = readNow(ContentFindings(resource)).map { it.code to it.message }

/** What a creator reads about the requirements of a variable while writing them. */
val RequirementFindingsTest by testSuite {
    test("a requirement reads the value and the previous one, fixed content and functions of them") {
        val page =
            setup("requirements-pure") {
                formulaPage {
                    definition("limit", intUse, 100)
                    formula("within", functionUse(parameters = listOf("amount" to intUse), result = booleanUse), "amount <= limit")
                    variable(
                        "purse",
                        requirements = rule("within(value) and value >= previous - 50", Var.Computed(Formula("\"Over ${'$'}{limit}\""))),
                    )
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            errorsOn(demo.named("purse")).shouldBeEmpty()
        }
    }

    test("what changes by itself is found at the rule that reads it, and a variable that nothing checks, also behind a definition") {
        val page =
            setup("requirements-live") {
                formulaPage {
                    variable("cap")
                    formula("doubled_cap", intUse, "cap * 2")
                    formula("this_hour", intUse, "now.hour")
                    formula("die", functionUse(result = intUse), "random(1, 6)")
                    variable("direct", requirements = rule("value <= cap"))
                    variable("hidden", requirements = rule("value <= doubled_cap"))
                    variable("timed", requirements = rule("value <= this_hour"))
                    variable("rolled", requirements = rule("value <= die()"))
                    variable("thrown", requirements = rule("chance(0.5)"))
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            for (name in listOf("direct", "hidden")) {
                problems(demo.named(name)) shouldBe
                    listOf(
                        "requirement_unguarded" to
                            "This is checked when this variable changes, not when `cap` does. Add a requirement to `cap` too.",
                    )
            }
            problems(demo.named("timed")) shouldBe listOf("requirement_reads_more" to "A requirement cannot read the clock.")
            for (name in listOf("rolled", "thrown")) {
                problems(demo.named(name)) shouldBe
                    listOf("requirement_reads_more" to "A requirement cannot read a random roll.")
            }
        }
    }

    test("a rule reads what is saved, not what an override or the game makes of it, also behind a definition") {
        val page =
            setup("requirements-overridden") {
                formulaPage {
                    variable("cap")
                    formula("shown_cap", intUse, "cap.overridden ?: 3")
                    variable("saved", requirements = rule("value <= cap.saved"))
                    variable("shown", requirements = rule("value <= cap.current"))
                    variable("hidden", requirements = rule("value <= shown_cap"))
                    variable("misty", requirements = rule("value <= mist(owner)"), kept = keyed("owner" to player))
                }
            }
        withSetup(page, catalog = chainCatalog) { demo ->
            settle()
            problems(demo.named("saved")).map { it.first } shouldBe listOf("requirement_unguarded")
            val refused = "A requirement cannot read what overrides make of `cap`, only what is saved."
            for (name in listOf("shown", "hidden")) problems(demo.named(name)) shouldBe listOf("requirement_reads_more" to refused)
            problems(demo.named("misty")) shouldBe
                listOf("requirement_reads_more" to "A requirement cannot read `mist`, which only a server knows.")
        }
    }

    test("a variable that a rule reads is guarded once a rule there reads this one in turn, and the own rows need no guard") {
        val page =
            setup("requirements-guarded") {
                formulaPage {
                    variable("cap", requirements = rule("value >= purse"))
                    variable("purse", requirements = rule("value <= cap"))
                    variable("coins", requirements = rule("coins.all.size <= 10"), kept = keyed("protagonist" to player))
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            for (name in listOf("cap", "purse")) problems(demo.named(name)).shouldBeEmpty()
            problems(demo.named("coins")).map { it.first } shouldBe listOf("reads_every_row")
        }
    }

    test("a rule reads the keys of what it judges by name") {
        val page =
            setup("requirements-keys") {
                formulaPage {
                    variable("vip", kept = keyed("protagonist" to player))
                    variable("debt", requirements = rule("value <= 0 or vip(owner) > 0"), kept = keyed("owner" to player))
                    variable("lost", requirements = rule("value <= 0 or vip(someone) > 0"), kept = keyed("owner" to player))
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            problems(demo.named("debt")).map { it.first } shouldBe listOf("requirement_unguarded")
            problems(demo.named("lost")).map { it.first } shouldBe listOf("formula_unknown_name")
        }
    }

    test("asking for every row warns, unless a filter asks for less or there is only one") {
        val page =
            setup("every-row") {
                formulaPage {
                    variable("coins", kept = keyed("protagonist" to player))
                    variable("prize")
                    formula("richest", intUse, "coins.all.sortedByDescending { it.value }.take(1).size")
                    formula("rich", intUse, "coins.all.filter { it.value > 100 }.size")
                    formula("broke", intUse, "coins.all.filter { it.value == 0 }.size")
                    formula("prizes", intUse, "prize.all.size")
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            for (name in listOf("richest", "rich")) {
                problems(demo.named(name)) shouldBe
                    listOf(
                        "reads_every_row" to
                            "This reads all that is stored of `coins`. " +
                            "A `filter` with `==` on a key or the value reads only what it needs.",
                    )
            }
            for (name in listOf("broke", "prizes")) problems(demo.named(name)).shouldBeEmpty()
        }
    }

    test("a live value, which only an engine has, is found at the rule, also behind a definition") {
        val page =
            setup("requirements-audience") {
                library {
                    books.book("lobby") {
                        pages.manifestPage("audiences") {
                            elements.formulaAudienceEntry("guests") {
                                name("guests")
                                criterion(Var.Value(true))
                            }
                        }
                        pages.staticPage("variables") {
                            elements.definition<Any?>("guest_count", intUse) {
                                name("guest_count")
                                value(input = computed("guests.members.size"))
                            }
                            mapOf("direct" to "value >= guests.members.size", "hidden" to "value >= guest_count").map { (key, condition) ->
                                elements
                                    .variable<Unit, Int>(key, ScalarKind.UNIT.use, intUse) {
                                        name(key)
                                        holds(oneValue(intUse, Var.Value(0)))
                                        requirements(rule(condition))
                                    }.id
                                    .toSkir()
                            }
                        }
                    }
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { variables ->
            settle()
            val live = "A requirement cannot read the live value `members`."
            variables.map(::problems) shouldBe List(2) { listOf("requirement_reads_more" to live) }
        }
    }

    test("a fixed value that is refused in a requirement has one finding") {
        val page =
            setup("requirements-refused-value") {
                formulaPage { variable("purse", requirements = rule("value <= Date(2026, 2, 30).day")) }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            problems(demo.named("purse")) shouldBe
                listOf("formula_failed" to "This formula failed: There is no day 30 of month 2 in the year 2026.")
        }
    }

    test("naming an entry reads none of its formulas, and a computed field of it is found, also through a reference") {
        val page =
            setup("requirements-references") {
                formulaPage {
                    variable("coins")
                    contextual("boss", "coins * 2")
                    formula("chief", refTo(FixtureContextEntryDefinition.id.use()), "boss")
                    variable("named", requirements = rule("value >= 0 or chief == boss"))
                    variable("titled", requirements = rule("value >= 0 or chief.name == \"Boss\""))
                    variable("direct", requirements = rule("value <= boss.chained"))
                    variable("behind", requirements = rule("value <= chief.chained"))
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            problems(demo.named("named")).shouldBeEmpty()
            problems(demo.named("titled")).shouldBeEmpty()
            problems(demo.named("direct")) shouldBe
                listOf(
                    "requirement_unguarded" to
                        "This is checked when this variable changes, not when `coins` does. Add a requirement to `coins` too.",
                )
            problems(demo.named("behind")) shouldBe
                listOf("requirement_reads_more" to "A requirement cannot read `chained` through a reference.")
        }
    }

    test("a default its own requirements refuse is found at the default") {
        val page =
            setup("requirements-default") {
                formulaPage {
                    variable("purse", Var.Computed(Formula("0 - 5")), rule("value >= 0", Var.Value("Insufficient funds")))
                    variable("level", Var.Value(1), rule("10 / (value - 1) > 0"))
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            problems(demo.named("purse")) shouldBe
                listOf("default_refused" to "The default does not meet a requirement: Insufficient funds")
            problems(demo.named("level")) shouldBe listOf("formula_failed" to "This formula failed: it divides by zero.")
        }
    }
}

package com.typewritermc.realm.formula

import com.typewritermc.authoring.field
import com.typewritermc.engine.audiences.criterion
import com.typewritermc.engine.audiences.formulaAudienceEntry
import com.typewritermc.engine.audiences.name
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.formula
import com.typewritermc.engine.events.formulaEventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.library.book
import com.typewritermc.library.condition
import com.typewritermc.library.library
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.commit
import com.typewritermc.realm.testing.declares
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.formulas
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.plainValueLocation
import com.typewritermc.realm.testing.record
import com.typewritermc.realm.testing.recordValue
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureHappening
import com.typewritermc.testing.routes.FixtureHappeningDefinition
import com.typewritermc.types.FORMULA_USE
import com.typewritermc.types.functionUse
import com.typewritermc.types.nullable
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.DataValue
import skirout.kernel.v1.resource_id.ResourceId

private fun RealmFixture.found(resource: ResourceId) =
    checks
        .findings()
        .flatMap { it.findings }
        .filter { it.primary?.resource == resource }
        .map { it.severity to it.message }

/** Where nothing makes a formula roll again, a creator hears so while writing it, and sees the roll it keeps. */
val RolledOnceTest by testSuite {
    test("a roll that never happens again is a warning at the formula, also behind a function") {
        val page =
            setup("rolled-once") {
                formulaPage {
                    formula("price", intUse, "random(1, 1_000_000)")
                    formula("other_price", intUse, "random(1, 1_000_000)")
                    formula("die", functionUse(result = intUse), "random(1, 6)")
                    formula("thrown", intUse, "die() + 1")
                    formula("named", intUse, "price + 1")
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            val warning =
                listOf(
                    DiagnosticSeverity.WARNING to
                        "This is rolled once and then stays the same. Roll it in changes to get a new one each time.",
                )
            found(demo.named("price")) shouldBe warning
            found(demo.named("thrown")) shouldBe warning
            found(demo.named("die")).shouldBeEmpty()
            found(demo.named("named")).shouldBeEmpty()

            val price = formulas.value(demo.named("price")) as Int
            formulas.value(demo.named("named")) shouldBe price + 1
            formulas.value(demo.named("other_price")) shouldNotBe price
        }
    }

    test("a function kept in a field of a record is found where it is called, and only there") {
        val dice = functionUse(parameters = listOf("sides" to intUse), result = intUse)
        val page =
            setup("rolled-field") {
                formulaPage {
                    definition(
                        "kit",
                        declares {
                            record {
                                field("rule", dice.nullable())
                                field("spare", dice.nullable())
                            }
                        },
                    ) { recordValue(it, "rule" to DataValue.NULL, "spare" to DataValue.NULL) }
                    formula("ruled", intUse, "let rule = kit.rule ?: { sides: Int -> 0 }\nrule(6)")
                    formula("spared", intUse, "let spare = kit.spare ?: { sides: Int -> 0 }\nspare(6)")
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            val rule = plainValueLocation(demo.named("kit")).field("rule")
            commit(
                EditIntent.createSetValue(at = rule, value = encoder.encode(FORMULA_USE.use, Formula("random(1, sides)"))),
            ).shouldBeCommitted()
            settle()
            found(demo.named("ruled")).map { it.first } shouldBe listOf(DiagnosticSeverity.WARNING)
            found(demo.named("spared")).shouldBeEmpty()
            found(demo.named("kit")).shouldBeEmpty()
        }
    }

    test("changes roll for every write, so they are not warned about") {
        val event =
            setup("rolled-each-time") {
                library {
                    books.book("loot") {
                        pages.sequencePage("loot") {
                            elements
                                .eventEntry<FixtureHappening>("signal", FixtureHappeningDefinition.id.use()) {
                                    name("signal")
                                    changes(Var.Computed(Formula("require(chance(0.5))")))
                                }.id
                                .toSkir()
                        }
                    }
                }
            }
        withSetup(event, catalog = routeFixtureCatalog) { signal ->
            settle()
            found(signal).shouldBeEmpty()
        }
    }

    test("a field of an entry rolls for every event, so it is neither warned about nor refused for one roll") {
        val events =
            setup("rolled-each-event") {
                library {
                    books.book("loot") {
                        pages.sequencePage("loot") {
                            // Half of these divide by zero for the roll their place alone would give.
                            List(16) { number ->
                                elements
                                    .eventEntry<FixtureHappening>("signal $number", FixtureHappeningDefinition.id.use()) {
                                        name("signal $number")
                                        condition(Var.Computed(Formula("10 / random(0, 1) > 3")))
                                    }.id
                                    .toSkir()
                            }
                        }
                    }
                }
            }
        withSetup(events, catalog = routeFixtureCatalog) { signals ->
            settle()
            signals.flatMap(::found).shouldBeEmpty()
        }
    }

    test("what is asked about a player and kept rolls once, so it is warned about") {
        val kept =
            setup("rolled-and-kept") {
                library {
                    val book =
                        books.book("loot") {
                            condition(Var.Computed(Formula("chance(0.5)")))
                            pages.manifestPage("audiences") {
                                elements.formulaAudienceEntry("lucky") {
                                    name("lucky")
                                    criterion(Var.Computed(Formula("chance(0.5)")))
                                }
                            }
                            pages.sequencePage("events") {
                                elements.formulaEventEntry("turned") {
                                    name("turned")
                                    formula(Var.Computed(Formula("chance(0.5)")))
                                }
                            }
                        }
                    book
                }
            }
        withSetup(kept, catalog = routeFixtureCatalog) {
            settle()
            checks
                .findings()
                .flatMap { it.findings }
                .count { it.code == "rolled_once" } shouldBe 3
        }
    }
}

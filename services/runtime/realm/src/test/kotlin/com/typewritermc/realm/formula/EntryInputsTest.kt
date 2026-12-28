package com.typewritermc.realm.formula

import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.variable
import com.typewritermc.extensions.basic.entries.sequence.actions.condition
import com.typewritermc.extensions.basic.entries.sequence.actions.inputs
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.formula.EntryInput
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.realm.authoring.readNow
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.displayOf
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.record
import com.typewritermc.realm.testing.references
import com.typewritermc.realm.testing.rename
import com.typewritermc.realm.testing.setFormula
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.types.Type
import com.typewritermc.types.nullable
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** The inputs an entry asks for: how formulas read them, what a link fills in for them, and what is wrong with either. */
val EntryInputsTest by testSuite {
    test("an entry and those behind it read an input by its name, and a rename changes only what a creator sees") {
        val content =
            chain("inputs-read") {
                val behind = step("behind", condition = reading("amount > 5"))
                val reward =
                    step("reward", inputs = mapOf("amount" to intUse), next = listOf(linkTo(behind)), condition = reading("amount > 1"))
                mapOf("reward" to reward, "behind" to behind)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val reward = entries.getValue("reward")
            val behind = entries.getValue("behind")

            errorCodesOn(reward) shouldBe emptyList()
            errorCodesOn(behind) shouldBe emptyList()
            references(behind) shouldBe listOf(TextSpan(0, 6) to reward)
            val stored = record(behind)

            commit(renameInput(reward, "price")).shouldBeCommitted()

            displayOf(reward) shouldBe "price > 1"
            displayOf(behind) shouldBe "price > 5"
            errorCodesOn(reward) shouldBe emptyList()
            errorCodesOn(behind) shouldBe emptyList()
            record(behind) shouldBe stored
        }
    }

    test("a variable after the dot of an input is that of the player it holds, and keeps its name after a rename") {
        val content =
            chain("inputs-keyed", variables = listOf("coins")) {
                val asked = mapOf("victim" to player, "amount" to intUse)
                mapOf(
                    "revenge" to step("revenge", inputs = asked, condition = reading("victim.coins > 5")),
                    "count" to step("count", inputs = asked, condition = reading("amount.coins > 5")),
                )
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val revenge = entries.getValue("revenge")
            errorCodesOn(revenge) shouldBe emptyList()
            errorCodesOn(entries.getValue("count")) shouldBe listOf("formula_unknown_member")
            val (input, coins) = references(revenge)
            input shouldBe (TextSpan(0, 6) to revenge)
            coins.first shouldBe TextSpan(7, 12)

            commit(rename(checkNotNull(coins.second), "gold")).shouldBeCommitted()

            displayOf(revenge) shouldBe "victim.gold > 5"
            errorCodesOn(revenge) shouldBe emptyList()
        }
    }

    test("a variable by its name alone is that of the protagonist the chain has, which the formula remembers") {
        val content =
            chain("inputs-protagonist", variables = listOf("coins")) {
                val last = step("last", condition = reading("coins > 5"))
                val second = step("second", next = listOf(linkTo(last)))
                mapOf(
                    "first" to step("first", inputs = mapOf("protagonist" to player), next = listOf(linkTo(second))),
                    "second" to second,
                    "last" to last,
                    "alone" to step("alone", condition = reading("coins > 5")),
                )
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val first = entries.getValue("first")
            val second = entries.getValue("second")
            val last = entries.getValue("last")
            errorCodesOn(last) shouldBe emptyList()
            errorsOn(entries.getValue("alone")).map { it.code } shouldBe listOf("formula_context_unfillable")
            val bound = references(last)
            bound.map { it.first } shouldBe listOf(TextSpan(0, 5), TextSpan(0, 5))
            bound.last().second shouldBe first

            commit(ask(second, "protagonist" to player)).shouldBeCommitted()

            errorCodesOn(last) shouldBe emptyList()
            references(last) shouldBe bound

            commit(renameInput(first, "victim")).shouldBeCommitted()

            errorCodesOn(last) shouldBe emptyList()
            references(last) shouldBe bound
        }
    }

    test("a live value by its name alone is of the protagonist a variable is of, which the formula remembers") {
        val content =
            chain("inputs-live") {
                val last = step("last", condition = reading("gameMode == Creative"))
                val theirs = step("theirs", inputs = mapOf("protagonist" to player), condition = reading("gameMode == Creative"))
                mapOf(
                    "first" to step("first", inputs = mapOf("protagonist" to player), next = listOf(linkTo(last), linkTo(theirs))),
                    "last" to last,
                    "theirs" to theirs,
                    "alone" to step("alone", condition = reading("gameMode == Creative")),
                )
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val (first, last, theirs, alone) = listOf("first", "last", "theirs", "alone").map(entries::getValue)
            settle()

            errorsOn(alone).map { it.code to it.message } shouldBe
                listOf(
                    "formula_context_unfillable" to
                        "`gameMode` needs a `protagonist`, and nothing here gives one. Write whose it is, as in `someone.gameMode`",
                )
            errorCodesOn(last) shouldBe emptyList()
            references(last) shouldBe listOf(TextSpan(0, 8) to first)
            errorCodesOn(theirs) shouldBe emptyList()
            references(theirs) shouldBe listOf(TextSpan(0, 8) to theirs)

            commit(renameInput(first, "victim")).shouldBeCommitted()

            errorCodesOn(last) shouldBe emptyList()
            displayOf(last) shouldBe "gameMode == Creative"
            references(last) shouldBe listOf(TextSpan(0, 8) to first)
        }
    }

    test("an entry that acts on a player needs a protagonist, which a link fills in and no input of its own may be called") {
        val content =
            chain("inputs-needed") {
                val greet = simpleMessageActionEntry("greet") { name("greet") }
                mapOf(
                    "given" to step("given", inputs = mapOf("protagonist" to player), next = listOf(linkTo(greet))),
                    "without" to step("without", next = listOf(linkTo(greet))),
                    "twice" to
                        simpleMessageActionEntry("twice") {
                            name("twice")
                            inputs(listOf(EntryInput("protagonist", Type(player))))
                        },
                )
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            settle()

            entries.mapValues { (_, entry) -> errorsOn(entry).map { it.code to it.message } } shouldBe
                mapOf(
                    "given" to emptyList(),
                    "without" to
                        listOf("link_input_missing" to "`greet` needs `protagonist` (record), which this link does not fill in."),
                    "twice" to listOf("input_name" to "Another input is already called `protagonist`."),
                )
        }
    }

    test("the nearest input takes a name, and a formula written before keeps the value it had") {
        val content =
            chain("inputs-nearest") {
                val last = step("last", condition = reading("amount > 5"))
                val second = step("second", next = listOf(linkTo(last)))
                val first = step("first", inputs = mapOf("amount" to intUse), next = listOf(linkTo(second)))
                mapOf("first" to first, "second" to second, "last" to last)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val first = entries.getValue("first")
            val second = entries.getValue("second")
            val last = entries.getValue("last")

            commit(ask(second, "amount" to intUse)).shouldBeCommitted()

            errorCodesOn(last) shouldBe emptyList()
            references(last) shouldBe listOf(TextSpan(0, 6) to first)
            displayOf(last) shouldBe "first.amount > 5"

            commit(setFormula(last, "true")).shouldBeCommitted()
            commit(setFormula(last, "amount > 7")).shouldBeCommitted()

            references(last) shouldBe listOf(TextSpan(0, 6) to second)
        }
    }

    test("an input written after its entry follows a rename, as its name alone does") {
        val content =
            chain("inputs-qualified") {
                val last = step("last", condition = reading("first.amount > 5"))
                val second = step("second", inputs = mapOf("amount" to intUse), next = listOf(linkTo(last)))
                val first = step("first", inputs = mapOf("amount" to intUse), next = listOf(linkTo(second)))
                mapOf("first" to first, "last" to last)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val first = entries.getValue("first")
            val last = entries.getValue("last")

            commit(renameInput(first, "price")).shouldBeCommitted()

            errorCodesOn(last) shouldBe emptyList()
            displayOf(last) shouldBe "first.price > 5"
        }
    }

    test("a drawn link is filled in with what the entry before it has under the same name, when the type fits") {
        val content =
            chain("inputs-filled") {
                val reward = step("reward", inputs = mapOf("amount" to intUse, "note" to intUse.nullable(), "bonus" to intUse))
                val first = step("first", inputs = mapOf("amount" to intUse, "note" to textUse), next = listOf(linkTo(reward)))
                mapOf("first" to first, "reward" to reward)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val first = entries.getValue("first")
            settle()

            val filled = readNow(FormulasOf(first)).single()
            filled.formula.source shouldBe "amount"
            filled.formula.references.map { it.target?.toSkir() to it.output } shouldBe listOf(first to inputsOf(first).first().key)
            errorsOn(first).map { it.code to it.message } shouldBe
                listOf("link_input_missing" to "`reward` needs `bonus` (Int), which this link does not fill in.")
        }
    }

    test("what a link fills in may use a value that can be missing once the condition of that link says it is there") {
        val content =
            chain("inputs-maybe") {
                val revenge = step("revenge", inputs = mapOf("killer" to player))
                val ways = listOf(linkTo(revenge, reading("killer != null")), linkTo(revenge))
                mapOf("kill" to step("kill", inputs = mapOf("killer" to player), next = ways))
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val kill = entries.getValue("kill")

            suspend fun wrongLinks(): List<Pair<String, PathSegment>> {
                settle()
                return errorsOn(kill).map {
                    it.code to
                        checkNotNull(it.primary)
                            .path.segments
                            .filterIsInstance<PathSegment.ItemWrapper>()
                            .first()
                }
            }
            val sites = readNow(FormulasOf(kill))
            val condition = sites.single { it.formula.source == "killer != null" }
            val (checked, unchecked) =
                sites.filter { it != condition }.map {
                    it.at.path.segments
                        .filterIsInstance<PathSegment.ItemWrapper>()
                        .first()
                }
            errorCodesOn(kill) shouldBe emptyList()

            commit(retypeInput(kill, player.nullable())).shouldBeCommitted()

            wrongLinks() shouldBe listOf("formula_type_mismatch" to unchecked)

            commit(setFormula(condition.at, "killer == null")).shouldBeCommitted()

            wrongLinks() shouldBe listOf("formula_type_mismatch" to checked, "formula_type_mismatch" to unchecked)
        }
    }

    test("a link into the middle of a chain says what the entries further on then miss") {
        val content =
            chain("inputs-middle") {
                val last = step("last", condition = reading("amount > 5"))
                val other = step("other", condition = reading("amount > 1"))
                val second = step("second", next = listOf(linkTo(last), linkTo(other)))
                mapOf(
                    "first" to step("first", inputs = mapOf("amount" to intUse), next = listOf(linkTo(second))),
                    "aside" to step("aside", next = listOf(linkTo(second))),
                    "second" to second,
                    "last" to last,
                    "other" to other,
                )
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            fun missed(entry: String) =
                readNow(ContentFindings(entries.getValue(entry))).filter { it.severity == DiagnosticSeverity.WARNING }.map { it.message }
            val said = "`last` and `other` use `amount` of `first`, which this link does not bring."
            missed("aside") shouldBe listOf(said)
            missed("first") shouldBe emptyList()
            missed("second") shouldBe emptyList()

            commit(setFormula(entries.getValue("other"), "true")).shouldBeCommitted()

            missed("aside") shouldBe listOf("`last` uses `amount` of `first`, which this link does not bring.")

            commit(ask(entries.getValue("second"), "amount" to intUse)).shouldBeCommitted()
            commit(setFormula(entries.getValue("last"), "true")).shouldBeCommitted()

            missed("aside") shouldBe emptyList()
        }
    }

    test("a value stays with its input when that changes: it no longer fits, or it fills in nothing") {
        val content =
            chain("inputs-changed") {
                val reward = step("reward", inputs = mapOf("amount" to intUse))
                val first = step("first", inputs = mapOf("amount" to intUse), next = listOf(linkTo(reward)))
                mapOf("first" to first, "reward" to reward)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val first = entries.getValue("first")
            val reward = entries.getValue("reward")
            errorCodesOn(first) shouldBe emptyList()

            commit(retypeInput(reward, textUse)).shouldBeCommitted()
            settle()
            errorsOn(first).map { it.code to it.message } shouldBe
                listOf("link_input_type" to "`reward` takes `amount` as String, not as Int.")

            commit(ask(reward)).shouldBeCommitted()
            errorCodesOn(first) shouldBe emptyList()
            readNow(ContentFindings(first)).map { it.code to it.severity } shouldBe
                listOf("link_input_unknown" to DiagnosticSeverity.WARNING)
        }
    }

    test("what a link fills in keeps what it reads when it moves to a link of another entry") {
        val content =
            chain("inputs-moved") {
                val reward = step("reward", inputs = mapOf("amount" to intUse))
                val between = step("between")
                val second = step("second", next = listOf(linkTo(reward), linkTo(between)))
                mapOf(
                    "first" to step("first", inputs = mapOf("amount" to intUse), next = listOf(linkTo(second))),
                    "second" to second,
                    "between" to between,
                    "reward" to reward,
                )
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val (first, second, between) = listOf("first", "second", "between").map(entries::getValue)
            settle()
            commit(ask(second, "amount" to intUse)).shouldBeCommitted()
            val links = record(second).valueAt(LINKS)?.unwrapNamed() as DataValue.ListValueWrapper

            commit(
                EditIntent.createInsert(at = ValueLocation.of(between, LINKS), after = null, item = links.value.items.first()),
            ).shouldBeCommitted()

            errorCodesOn(between) shouldBe emptyList()
            references(between) shouldBe listOf(TextSpan(0, 6) to first)
            displayOf(between) shouldBe "first.amount"
        }
    }

    test("an input needs a name that nothing else it could mean already has") {
        val content =
            chain("inputs-named", variables = listOf("coins")) {
                mapOf(
                    "blank" to step("blank", inputs = mapOf("" to intUse)),
                    "variable" to step("variable", inputs = mapOf("coins" to intUse)),
                    "twice" to step("twice"),
                )
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            commit(ask(entries.getValue("twice"), "amount" to intUse, "amount" to textUse)).shouldBeCommitted()
            settle()

            entries.mapValues { (_, entry) -> errorsOn(entry).map { it.code to it.message } } shouldBe
                mapOf(
                    "blank" to listOf("input_name" to "An input needs a name."),
                    "variable" to listOf("input_name" to "A variable is already called `coins`."),
                    "twice" to listOf("input_name" to "Another input is already called `amount`."),
                )
        }
    }
}

private val LINKS = ValuePath.root.field("triggers")

private fun RealmFixture.inputsOf(entry: ResourceId): List<DeclaredOutput> = readNow(InputsOf(entry)).toList()

private fun RealmFixture.renameInput(
    entry: ResourceId,
    name: String,
): EditIntent = setInput(entry, "name", DataValue.StringValueWrapper(name))

private fun RealmFixture.retypeInput(
    entry: ResourceId,
    type: TypeUse,
): EditIntent = setInput(entry, "type", DataValue.TypeUseWrapper(type))

private fun RealmFixture.setInput(
    entry: ResourceId,
    field: String,
    value: DataValue,
): EditIntent {
    val input = ItemId(value = inputsOf(entry).first().key)
    return EditIntent.createSetValue(at = ValueLocation.of(entry, INPUTS.item(input).field(field)), value = value)
}

package com.typewritermc.realm.formula

import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.default
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.events.InteractionContext
import com.typewritermc.extensions.basic.entries.sequence.actions.SimpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.condition
import com.typewritermc.extensions.basic.entries.sequence.actions.inputs
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.triggers
import com.typewritermc.formula.EntryInput
import com.typewritermc.formula.EntryInputDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.Var
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.realm.authoring.readNow
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmCatalog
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
import com.typewritermc.setup.Setup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.SetupList
import com.typewritermc.setup.setup
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.Type
import com.typewritermc.types.namedUse
import com.typewritermc.types.nullable
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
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
        withSetup(content, catalog = inputCatalog) { entries ->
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
        withSetup(content, catalog = inputCatalog) { entries ->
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
        withSetup(content, catalog = inputCatalog) { entries ->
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
        withSetup(content, catalog = inputCatalog) { entries ->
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
        withSetup(content, catalog = inputCatalog) { entries ->
            val first = entries.getValue("first")
            val second = entries.getValue("second")
            val last = entries.getValue("last")

            commit(ask(second, "amount" to intUse)).shouldBeCommitted()

            errorCodesOn(last) shouldBe emptyList()
            references(last) shouldBe listOf(TextSpan(0, 6) to first)

            commit(setFormula(last, "true")).shouldBeCommitted()
            commit(setFormula(last, "amount > 7")).shouldBeCommitted()

            references(last) shouldBe listOf(TextSpan(0, 6) to second)
        }
    }

    test("a drawn link is filled in with what the entry before it has under the same name, when the type fits") {
        val content =
            chain("inputs-filled") {
                val reward = step("reward", inputs = mapOf("amount" to intUse, "note" to intUse.nullable(), "bonus" to intUse))
                val first = step("first", inputs = mapOf("amount" to intUse, "note" to textUse), next = listOf(linkTo(reward)))
                mapOf("first" to first, "reward" to reward)
            }
        withSetup(content, catalog = inputCatalog) { entries ->
            val first = entries.getValue("first")
            settle()

            val filled = readNow(FormulasOf(first)).single()
            filled.formula.source shouldBe "amount"
            filled.formula.references.map { it.target?.toSkir() to it.output } shouldBe listOf(first to inputsOf(first).first().key)
            errorsOn(first).map { it.code to it.message } shouldBe
                listOf("link_input_missing" to "`reward` needs `bonus` (Int), which this link does not fill in.")
        }
    }

    test("a value stays with its input when that changes: it no longer fits, or it fills in nothing") {
        val content =
            chain("inputs-changed") {
                val reward = step("reward", inputs = mapOf("amount" to intUse))
                val first = step("first", inputs = mapOf("amount" to intUse), next = listOf(linkTo(reward)))
                mapOf("first" to first, "reward" to reward)
            }
        withSetup(content, catalog = inputCatalog) { entries ->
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

    test("an input needs a name that nothing else it could mean already has") {
        val content =
            chain("inputs-named", variables = listOf("coins")) {
                mapOf(
                    "blank" to step("blank", inputs = mapOf("" to intUse)),
                    "variable" to step("variable", inputs = mapOf("coins" to intUse)),
                    "twice" to step("twice"),
                )
            }
        withSetup(content, catalog = inputCatalog) { entries ->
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

private val player: TypeUse = ProtagonistDefinition.id.use()

private typealias Steps = SetupList<SequenceEntry>

/** The [entries] of one sequence page, beside [variables] every player has a number of. */
private fun chain(
    name: String,
    variables: List<String> = emptyList(),
    entries: Steps.() -> Map<String, SetupHandle<*>>,
): Setup<Map<String, ResourceId>> =
    setup(name) {
        library {
            books.book("harbour") {
                pages.staticPage("score") {
                    variables.forEach { variable ->
                        elements.variable<Protagonist, Int>(variable, ProtagonistDefinition.id.use(), intUse) {
                            this.name(variable)
                            default(Var.Value(0))
                        }
                    }
                }
                pages.sequencePage("crossing") { elements.entries().mapValues { (_, handle) -> handle.id.toSkir() } }
            }
        }
    }

private fun reading(source: String): Var<Boolean, InteractionContext> = Var.Computed(Formula(source))

private fun Steps.step(
    key: String,
    inputs: Map<String, TypeUse> = emptyMap(),
    next: List<Link> = emptyList(),
    condition: Var<Boolean, InteractionContext> = Var.Value(true),
): SetupHandle<SimpleActionEntry> =
    simpleActionEntry(key) {
        name(key)
        inputs(inputs.map { (name, type) -> EntryInput(name, Type(type)) })
        triggers(next)
        condition(condition)
    }

private fun RealmFixture.inputsOf(entry: ResourceId): List<DeclaredOutput> = readNow(InputsOf(entry)).toList()

private val INPUTS = ValuePath.root.field("inputs")

/** Has [entry] ask for exactly [inputs]. */
private fun RealmFixture.ask(
    entry: ResourceId,
    vararg inputs: Pair<String, TypeUse>,
): EditIntent {
    val list = StandardTypes.list.namedUse(listOf(EntryInputDefinition.id.use())).use
    return EditIntent.createSetValue(
        at = ValueLocation.of(entry, INPUTS),
        value = encoder.encode(list, inputs.map { (name, type) -> EntryInput(name, Type(type)) }),
    )
}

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

/** The catalog of a deployment whose chains have an action for a step. */
private val inputCatalog =
    RealmCatalog(artifacts = routeFixtureCatalog.artifacts + RealmCatalog.extension("typewritermc:basic", SimpleActionEntry::class))

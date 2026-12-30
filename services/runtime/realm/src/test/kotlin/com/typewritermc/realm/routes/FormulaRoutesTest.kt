package com.typewritermc.realm.routes

import com.typewritermc.authoring.ValueReplacement
import com.typewritermc.authoring.edit.toDataValue
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.payload
import com.typewritermc.authoring.writeField
import com.typewritermc.engine.events.linkTo
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.Var
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.StoredReference
import com.typewritermc.formula.check.restating
import com.typewritermc.formula.execution.thingType
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.formulaComplete
import com.typewritermc.protocol.transport.generated.formulaDisplay
import com.typewritermc.protocol.transport.generated.formulaExplain
import com.typewritermc.protocol.transport.generated.formulaFix
import com.typewritermc.protocol.transport.generated.formulaTypes
import com.typewritermc.realm.authoring.readNow
import com.typewritermc.realm.formula.chain
import com.typewritermc.realm.formula.chainCatalog
import com.typewritermc.realm.formula.reading
import com.typewritermc.realm.formula.step
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.FormulaPage
import com.typewritermc.realm.testing.OreServer
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.commitDefinition
import com.typewritermc.realm.testing.delete
import com.typewritermc.realm.testing.displayOf
import com.typewritermc.realm.testing.fieldKey
import com.typewritermc.realm.testing.formulaLibrary
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.plainType
import com.typewritermc.realm.testing.rename
import com.typewritermc.realm.testing.serve
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.setup.Setup
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureOreDefinition
import com.typewritermc.testkit.setup.SetupField
import com.typewritermc.testkit.setup.fields
import com.typewritermc.types.functionUse
import com.typewritermc.types.toResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.AuthoringObservationId
import skirout.editor.v1.formula.CompleteFormulaRequest
import skirout.editor.v1.formula.CompleteFormulaResponse
import skirout.editor.v1.formula.DisplayFormulaRequest
import skirout.editor.v1.formula.DisplayFormulaResponse
import skirout.editor.v1.formula.ExplainFormulaRequest
import skirout.editor.v1.formula.ExplainFormulaResponse
import skirout.editor.v1.formula.FormulaCompletion
import skirout.editor.v1.formula.FormulaCompletionKind
import skirout.editor.v1.formula.FormulaDisplay
import skirout.editor.v1.formula.FormulaDisplayName
import skirout.editor.v1.formula.FormulaExplanation
import skirout.editor.v1.formula.FormulaTextPart
import skirout.editor.v1.formula.FormulaTextSpan
import skirout.editor.v1.formula.OfferTypesRequest
import skirout.editor.v1.formula.OfferTypesResponse
import skirout.editor.v1.formula.PrepareInputFixesRequest
import skirout.editor.v1.formula.PrepareInputFixesResponse
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

val FormulaRoutesTest by testSuite {
    val page =
        setup("formula-completion") {
            formulaPage {
                definition("base_reward", intUse, 50)
                formula("total", intUse, "1")
                formula("prize", intUse, "base_reward + 1")
                formula("scaled", functionUse(parameters = listOf("level" to intUse), result = intUse), "level")
            }
        }

    val ores =
        setup("formula-ores") {
            formulaPage {
                val protagonist = listOf("protagonist" to ProtagonistDefinition.id.use())
                formula("pick", functionUse(context = protagonist, result = FixtureOreDefinition.id.use()), "fixture.ore.coal")
            }
        }

    test("the text at the caret is completed with what the formula can read, whatever text is saved there") {
        withFormulas(page) { demo, wire ->
            wire.completed(asking(demo, "2 * base_")) shouldBe
                listOf(
                    FormulaCompletion(
                        label = "base_reward",
                        kind = FormulaCompletionKind.VALUE,
                        detail = "Int",
                        insert = "base_reward",
                        replace = FormulaTextSpan(start = 4, end = 9),
                        about = null,
                    ),
                )
        }
    }

    test("an unsaved rename is offered to its author alone") {
        withFormulas(page) { demo, wire ->
            val renamed = mapOf(demo.baseReward to views.read { it.resources.getValue(demo.baseReward) }.named("bounty"))

            wire.completed(asking(demo, "boun", edited = renamed)).map { it.label } shouldBe listOf("bounty")
            wire.completed(asking(demo, "boun")) shouldBe emptyList()
        }
    }

    test("a formula nobody wrote yet is completed as an empty one") {
        withFormulas(page) { demo, wire ->
            val source = asking(demo, "").at.path.field("source")
            val body = readNow(FormulasOf(demo.named("scaled"))).single().at.path
            val unwritten = views.read { it.resources.getValue(demo.total) }.unfilledAt(source)
            val bodiless = views.read { it.resources.getValue(demo.named("scaled")) }.unfilledAt(body)

            wire.completed(asking(demo, "", mapOf(demo.total to unwritten))).map { it.label } shouldContain "base_reward"
            val inBody = asking(demo, "", mapOf(demo.named("scaled") to bodiless), of = demo.named("scaled"))
            wire.completed(inBody).map { it.label } shouldContainAll listOf("level", "base_reward")
        }
    }

    test("a formula is read with the names its elements have now, also those only the caller gave them") {
        withFormulas(page) { demo, wire ->
            val renamed = mapOf(demo.baseReward to views.read { it.resources.getValue(demo.baseReward) }.named("bounty"))

            wire.displayed(reading(demo.named("prize"), renamed)) shouldBe "bounty + 1"
            wire.displayed(reading(demo.named("prize"))) shouldBe "base_reward + 1"
            commit(rename(demo.baseReward, "the bounty")).shouldBeCommitted()
            wire.displayed(reading(demo.named("prize"))) shouldBe "`the bounty` + 1"
        }
    }

    test("text its author did not save yet is read as they wrote it") {
        withFormulas(page) { demo, wire ->
            commit(rename(demo.baseReward, "bounty")).shouldBeCommitted()
            val prize = demo.named("prize")
            val site = readNow(FormulasOf(prize)).single()
            val source = site.at.path.field("source")
            val typed = views.read { it.resources.getValue(prize) }.with(source, DataValue.StringValueWrapper("bounty + 20"))

            wire.displayed(reading(prize, mapOf(prize to typed))) shouldBe "bounty + 20"
        }
    }

    test("a name completed after a rename is read as the element it still means") {
        withFormulas(page) { demo, wire ->
            commit(rename(demo.baseReward, "bounty")).shouldBeCommitted()
            commitDefinition("bounty", plainType(textUse)).created()

            wire.completed(asking(demo, "bounty.abs", of = demo.named("prize"))).map { it.label } shouldContain "abs"
            wire.completed(asking(demo, "bounty.abs")) shouldBe emptyList()
        }
    }

    test("a display says where each name the realm keeps stands in the source and in the text") {
        withFormulas(page) { demo, wire ->
            commit(rename(demo.baseReward, "the bounty")).shouldBeCommitted()

            wire.display(reading(demo.named("prize"))) shouldBe
                DisplayFormulaResponse.DisplayWrapper(
                    FormulaDisplay(
                        text = "`the bounty` + 1",
                        names = listOf(FormulaDisplayName(stored = span(0, 11), shown = span(0, 12))),
                    ),
                )
        }
    }

    test("text an editor states over the saved one is read as it is, though the source is the same") {
        withFormulas(page) { demo, wire ->
            commit(rename(demo.baseReward, "bounty")).shouldBeCommitted()
            commitDefinition("base_reward", plainType(textUse)).created()
            val prize = demo.named("prize")

            val anew = restating(prize, "base_reward + 1", emptyList())
            wire.displayed(reading(prize, anew)) shouldBe "base_reward + 1"
            wire.explained(explaining(prize, "base_reward", anew)).parts.map { it.type } shouldBe listOf("String")

            val kept = restating(prize, "base_reward + 1", listOf(TextSpan(0, 11) to demo.baseReward))
            wire.explained(explaining(prize, "base_reward + 1", kept)).problems shouldBe emptyList()
        }
    }

    test("typed text is explained as saving it would read it, in a value and in a body") {
        withFormulas(page) { demo, wire ->
            val explained = wire.explained(explaining(demo.total, "base_reward + nothing_here"))
            explained.problems.map { it.span to it.code } shouldBe listOf(span(14, 26) to "formula_unknown_name")
            explained.parts shouldContain FormulaTextPart(span = span(0, 11), type = "Int", from = null)

            val body = wire.explained(explaining(demo.named("scaled"), "level * 2"))
            body.problems shouldBe emptyList()
            body.parts shouldContain FormulaTextPart(span = span(0, 5), type = "Int", from = null)

            wire.explained(explaining(demo.total, "")) shouldBe
                FormulaExplanation(problems = emptyList(), parts = emptyList(), notes = emptyList())
        }
    }

    test("a value a server lacks is explained where it is written, unless the formula never gets to it there") {
        withFormulas(ores) { demo, wire ->
            serve(OreServer("dungeons", mapOf("coal" to 50, "silver" to 5)), OreServer("lobby", mapOf("coal" to 30)))
            val pick = demo.named("pick")

            val problem = wire.explained(explaining(pick, "fixture.ore.silver")).problems.single()
            problem.span shouldBe span(0, 18)
            problem.message shouldBe "The ore `silver` does not exist on lobby."

            val inside = wire.explained(explaining(pick, "FixtureVein(fixture.ore.silver, 1).ore")).problems.single()
            inside.span shouldBe span(12, 30)
            inside.message shouldBe "The ore `silver` does not exist on lobby."

            val asked = "if (fixture.ore.silver.isOnServer) { fixture.ore.silver } else { fixture.ore.coal }"
            wire.explained(explaining(pick, asked)).problems shouldBe emptyList()
        }
    }

    test("a value written out by name completes to what any server has") {
        withFormulas(ores) { demo, wire ->
            serve(OreServer("dungeons", mapOf("coal" to 50, "silver" to 5)), OreServer("lobby", mapOf("coal" to 30, "gold" to 1)))
            val pick = demo.named("pick")

            wire.completed(asking(demo, "fixture.", of = pick)).map { it.label } shouldContain "ore"
            wire.completed(asking(demo, "fixture.ore.", of = pick)).map { it.label } shouldBe listOf("coal", "gold", "silver")
            wire.completed(asking(demo, "engine.rel", of = pick)).map { it.label } shouldBe listOf("release")
        }
    }

    test("a value servers only say of themselves completes to what they said, also from its digits") {
        withFormulas(ores) { demo, wire ->
            serve(OreServer("dungeons", emptyMap(), release = 2), OreServer("lobby", emptyMap(), release = 1), OreServer("arena", null))
            val pick = demo.named("pick")

            wire.completed(asking(demo, "engine.edition == fixture.edition.", of = pick)).map { it.label } shouldBe listOf("1.1", "2.1")
            wire.completed(asking(demo, "engine.edition == fixture.edition.2", of = pick)).single().insert shouldBe "`2.1`"
        }
    }

    test("a deleted name is explained where it stands") {
        withFormulas(page) { demo, wire ->
            commit(delete(demo.baseReward)).shouldBeCommitted()

            val problem = wire.explained(explaining(demo.named("prize"), "2 + base_reward")).problems.single()
            problem.span shouldBe span(4, 15)
            problem.code shouldBe "formula_deleted_reference"
        }
    }

    test("an explanation is asked for as a completion is") {
        withFormulas(page) { demo, wire ->
            wire.explain(explaining(demo.total, "1".repeat(20_001))).shouldBeInstanceOf<ExplainFormulaResponse.InvalidErrorWrapper>()
            wire
                .explain(explaining(demo.total, "1").copy(generation = CatalogGeneration(value = "previous")))
                .shouldBeInstanceOf<ExplainFormulaResponse.CatalogChangedErrorWrapper>()
            val earlier = explaining(demo.total, "1")
            commit(rename(demo.baseReward, "bounty")).shouldBeCommitted()
            wire.explain(earlier).shouldBeInstanceOf<ExplainFormulaResponse.StaleObservationErrorWrapper>()
        }
    }

    test("a display is asked for as a completion is") {
        withFormulas(page) { demo, wire ->
            val earlier = reading(demo.total)
            commit(rename(demo.baseReward, "bounty")).shouldBeCommitted()

            wire.display(earlier).shouldBeInstanceOf<DisplayFormulaResponse.StaleObservationErrorWrapper>()
            wire
                .display(reading(demo.total).copy(generation = CatalogGeneration(value = "previous")))
                .shouldBeInstanceOf<DisplayFormulaResponse.CatalogChangedErrorWrapper>()
            wire
                .display(reading(demo.total).copy(at = ValueLocation.of(demo.baseReward)))
                .shouldBeInstanceOf<DisplayFormulaResponse.InvalidErrorWrapper>()
                .value.diagnostics
                .single()
                .code shouldBe "invalid_display"
        }
    }

    test("a fix comes back as an edit its author can commit, and is asked for as a completion is") {
        val content =
            chain("route-fix") {
                val reward = step("reward", condition = reading("start.amount > 5"))
                val start = step("start", inputs = mapOf("amount" to intUse), next = listOf(linkTo(reward)))
                val shortcut = step("shortcut", next = listOf(linkTo(reward)))
                mapOf("start" to start, "shortcut" to shortcut, "reward" to reward)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            withFormulaRoutes { wire ->
                val reward = entries.getValue("reward")
                val request = fixing(reward)

                val fix =
                    wire
                        .fix(request)
                        .shouldBeInstanceOf<PrepareInputFixesResponse.FixesWrapper>()
                        .value.items
                        .single()
                fix.asked shouldBe listOf(reward)
                commit(fix.edit).shouldBeCommitted()

                displayOf(reward) shouldBe fix.text
                wire.fix(request).shouldBeInstanceOf<PrepareInputFixesResponse.StaleObservationErrorWrapper>()
                wire
                    .fix(fixing(reward).copy(generation = CatalogGeneration(value = "previous")))
                    .shouldBeInstanceOf<PrepareInputFixesResponse.CatalogChangedErrorWrapper>()
                wire
                    .fix(fixing(reward).copy(at = ValueLocation.of(reward)))
                    .shouldBeInstanceOf<PrepareInputFixesResponse.InvalidErrorWrapper>()
            }
        }
    }

    test("a fix is of the text its author sees, also before that is saved and after what it names is called something else") {
        val content =
            chain("route-fix-typed") {
                fun formulaOf(
                    key: String,
                    source: String,
                ) = step(key, condition = reading(source))
                val new = formulaOf("new", "true")
                val rewritten = formulaOf("rewritten", "amount > 5")
                val renamed = formulaOf("renamed", "start.amount > 5")
                val readers = listOf(new, rewritten, renamed)
                val start = step("start", inputs = mapOf("amount" to intUse), next = readers.map { linkTo(it) })
                val shortcut = step("shortcut", next = readers.map { linkTo(it) })
                mapOf("new" to new, "rewritten" to rewritten, "renamed" to renamed, "start" to start, "shortcut" to shortcut)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            withFormulaRoutes { wire ->
                val typed = mapOf("new" to "start.amount > 5", "rewritten" to "100000 < amount")
                val asked =
                    typed.map { (key, source) -> entries.getValue(key).let { key to fixing(it, source, retyping(it, source)) } }.toMap()

                fun textsOf(response: PrepareInputFixesResponse) =
                    response
                        .shouldBeInstanceOf<PrepareInputFixesResponse.FixesWrapper>()
                        .value.items
                        .map { it.text }

                asked.mapValues { (_, request) -> textsOf(wire.fix(request)) } shouldBe
                    mapOf("new" to listOf("amount > 5"), "rewritten" to listOf("100000 < amount"))

                commit(rename(entries.getValue("start"), "opening")).shouldBeCommitted()
                val renamed = entries.getValue("renamed")
                displayOf(renamed) shouldBe "opening.amount > 5"
                textsOf(wire.fix(fixing(renamed))) shouldBe listOf("amount > 5")
            }
        }
    }

    test("an explanation tells which problem an input can take away") {
        val content =
            chain("route-needs-input") {
                val reward = step("reward", condition = reading("start.amount > 5"))
                val start = step("start", inputs = mapOf("amount" to intUse), next = listOf(linkTo(reward)))
                val shortcut = step("shortcut", next = listOf(linkTo(reward)))
                mapOf("start" to start, "shortcut" to shortcut, "reward" to reward)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            withFormulaRoutes { wire ->
                val explained = wire.explained(explaining(entries.getValue("reward"), "start.amount > 5 and nobody"))

                explained.problems.map { it.code to it.needsInput } shouldBe
                    listOf("formula_output_sometimes" to true, "formula_unknown_name" to false)
            }
        }
    }

    test("the types creators made are offered where a formula can name them, each as what its resource holds") {
        val library =
            setup("offered-types") {
                formulaLibrary {
                    book("near") {
                        page("near-page") {
                            holding("Party", fields(SetupField("bank", intUse, Var.Value(0))))
                            variable("coins")
                            definition("limit", intUse, 5)
                            customType("Reward") { field("gold", intUse) }
                            formula("Computed", ScalarKind.TYPE.use, "Reward")
                        }
                    }
                    book("far") { page("far-page") { holding("Guild", fields()) } }
                }
            }
        withFormulas(library) { demo, wire ->
            suspend fun offered(name: String): Set<TypeUse> {
                val request =
                    OfferTypesRequest(generation = generation, context = readRequest().context, at = ValueLocation.of(demo.named(name)))
                val answer = wire.call(RealmRouteScope::formulaTypes, request)
                return answer
                    .shouldBeInstanceOf<OfferTypesResponse.OfferedWrapper>()
                    .value.types
                    .toSet()
            }
            val party = thingType(demo.named("Party"))
            offered("coins") shouldBe setOf(party, fieldKey(demo.named("Reward")))
            offered("Reward") shouldBe setOf(party)
            offered("Guild") shouldBe setOf(thingType(demo.named("Guild")))
        }
    }

    test("a caller that saw an earlier state or another catalog is told the current one") {
        withFormulas(page) { demo, wire ->
            val earlier = asking(demo, "base_")
            commit(rename(demo.baseReward, "bounty")).shouldBeCommitted()

            wire
                .complete(earlier)
                .shouldBeInstanceOf<CompleteFormulaResponse.StaleObservationErrorWrapper>()
                .value.actual shouldBe AuthoringObservationId(value = views.read { it.observationId })
            wire
                .complete(asking(demo, "base_").copy(generation = CatalogGeneration(value = "previous")))
                .shouldBeInstanceOf<CompleteFormulaResponse.CatalogChangedErrorWrapper>()
                .value.actualGeneration shouldBe generation
        }
    }

    test("a request no caller may send is refused with the reason") {
        withFormulas(page) { demo, wire ->
            val refused =
                mapOf(
                    asking(demo, "base_").copy(caret = 6) to "outside the formula",
                    asking(demo, "base_").copy(caret = -1) to "outside the formula",
                    asking(demo, "1".repeat(20_001)) to "up to 20000 characters",
                    asking(demo, "base_").copy(at = ValueLocation.of(demo.baseReward)) to "no formula",
                    asking(demo, "base_").copy(at = ValueLocation.of(ResourceId(value = "never-saved"))) to "no formula",
                )
            refused.forEach { (request, reason) ->
                withClue(reason) {
                    val diagnostic =
                        wire
                            .complete(request)
                            .shouldBeInstanceOf<CompleteFormulaResponse.InvalidErrorWrapper>()
                            .value.diagnostics
                            .single()
                    diagnostic.code shouldBe "invalid_completion"
                    diagnostic.message shouldContain reason
                }
            }
        }
    }
}

private suspend fun withFormulas(
    page: Setup<FormulaPage>,
    test: suspend RealmFixture.(FormulaPage, RouteFixture) -> Unit,
) = withSetup(page, catalog = routeFixtureCatalog) { demo -> withFormulaRoutes { wire -> test(demo, wire) } }

private suspend fun RealmFixture.withFormulaRoutes(test: suspend (RouteFixture) -> Unit) =
    RouteFixture { address, _ -> communicatorRoutes { FormulaRoutes(views, address).register(this) } }.use { test(it) }

/** Asks for the end of [source], typed in the formula [of] an element, the total unless given, over the unsaved records [edited]. */
private fun RealmFixture.asking(
    demo: FormulaPage,
    source: String,
    edited: Map<ResourceId, AuthoringRecord> = emptyMap(),
    of: ResourceId = demo.total,
) = CompleteFormulaRequest(
    generation = generation,
    context = readRequest(edited = edited).context,
    at = readNow(FormulasOf(of)).single().at,
    source = source,
    caret = source.length,
)

/** Asks how the formula of [resource] reads, over the unsaved records [edited]. */
private fun RealmFixture.reading(
    resource: ResourceId,
    edited: Map<ResourceId, AuthoringRecord> = emptyMap(),
) = DisplayFormulaRequest(
    generation = generation,
    context = readRequest(edited = edited).context,
    at = readNow(FormulasOf(resource)).single().at,
)

private fun span(
    start: Int,
    end: Int,
) = FormulaTextSpan(start = start, end = end)

/** Asks what [source], typed in the formula of [resource], is, over the unsaved records [edited]. */
private fun RealmFixture.explaining(
    resource: ResourceId,
    source: String,
    edited: Map<ResourceId, AuthoringRecord> = emptyMap(),
) = ExplainFormulaRequest(
    generation = generation,
    context = readRequest(edited = edited).context,
    at = readNow(FormulasOf(resource)).single().at,
    source = source,
)

/** Asks for the fixes of [source] as the formula of [resource], over the unsaved records [edited]. */
private fun RealmFixture.fixing(
    resource: ResourceId,
    source: String = displayOf(resource),
    edited: Map<ResourceId, AuthoringRecord> = emptyMap(),
) = PrepareInputFixesRequest(
    generation = generation,
    context = readRequest(edited = edited).context,
    at = readNow(FormulasOf(resource)).single().at,
    source = source,
)

/** The unsaved record of [resource] once its formula holds [source] beside the references of the text that is saved. */
private fun RealmFixture.retyping(
    resource: ResourceId,
    source: String,
): Map<ResourceId, AuthoringRecord> {
    val saved = readNow(FormulasOf(resource)).single()
    return views.read { view ->
        val typed = saved.formula.copy(source = source).toDataValue(view.catalog, resource)
        mapOf(resource to view.resources.getValue(resource).with(saved.at.path, typed))
    }
}

/** The unsaved record of [resource] once its formula holds [source], stating that each span of [kept] still means its resource. */
private fun RealmFixture.restating(
    resource: ResourceId,
    source: String,
    kept: List<Pair<TextSpan, ResourceId>>,
): Map<ResourceId, AuthoringRecord> {
    val stated = StoredFormula(source).restating(kept.map { (at, target) -> StoredReference(at, target.toResourceId()) })
    val at = readNow(FormulasOf(resource)).single().at.path
    return views.read { view ->
        mapOf(resource to view.resources.getValue(resource).with(at, stated.toDataValue(view.catalog, resource)))
    }
}

private suspend fun RouteFixture.explain(request: ExplainFormulaRequest) = call(RealmRouteScope::formulaExplain, request)

private suspend fun RouteFixture.explained(request: ExplainFormulaRequest): FormulaExplanation =
    explain(request).shouldBeInstanceOf<ExplainFormulaResponse.ExplanationWrapper>().value

private suspend fun RouteFixture.fix(request: PrepareInputFixesRequest) = call(RealmRouteScope::formulaFix, request)

private suspend fun RouteFixture.display(request: DisplayFormulaRequest) = call(RealmRouteScope::formulaDisplay, request)

private suspend fun RouteFixture.displayed(request: DisplayFormulaRequest): String =
    display(request).shouldBeInstanceOf<DisplayFormulaResponse.DisplayWrapper>().value.text

private suspend fun RouteFixture.complete(request: CompleteFormulaRequest) = call(RealmRouteScope::formulaComplete, request)

private suspend fun RouteFixture.completed(request: CompleteFormulaRequest): List<FormulaCompletion> =
    complete(request).shouldBeInstanceOf<CompleteFormulaResponse.CompletionsWrapper>().value.items

private fun AuthoringRecord.named(name: String): AuthoringRecord =
    copy(fields = fields.map { if (it.name == "name") it.copy(value = DataValue.StringValueWrapper(name)) else it })

private fun AuthoringRecord.unfilledAt(path: ValuePath): AuthoringRecord = with(path, DataValue.UNFILLED)

/** This record with [value] written at [path]. */
private fun AuthoringRecord.with(
    path: ValuePath,
    value: DataValue,
): AuthoringRecord {
    val replacement = DataValue.RecordWrapper(payload).writeField(path, value)
    val written = replacement.shouldBeInstanceOf<ValueReplacement.Replaced>().value
    return copy(fields = written.shouldBeInstanceOf<DataValue.RecordWrapper>().value.fields)
}

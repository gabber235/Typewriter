package com.typewritermc.formula.chain

import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.root
import com.typewritermc.discovery.ChainDeclarations
import com.typewritermc.discovery.KeepDeclaration
import com.typewritermc.discovery.LinkDeclaration
import com.typewritermc.discovery.LinkField
import com.typewritermc.discovery.OutputDeclaration
import com.typewritermc.formula.check.OutputLoss
import com.typewritermc.formula.check.OutputName
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.DefaultCheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.qualified
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.compiled_content.CompilationContext
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.CompiledEdgeOrigin
import skirout.editor.v1.compiled_content.CompiledResourceKey
import skirout.editor.v1.compiled_content.InstancePath
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.NamedTypeTemplate
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeParameter
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

private val REFUSABLE = TypeDefinitionId.qualified("chain", "Refusable")
private val LISTENER = TypeDefinitionId.qualified("chain", "Listener")
private val CHOICE = TypeDefinitionId.qualified("chain", "Choice")
private val STEP = TypeDefinitionId.qualified("chain", "Step")
private val FOLLOWER = TypeDefinitionId.qualified("chain", "Follower")
private val CHANGE = TypeDefinitionId.qualified("chain", "Change")
private val TRIGGERS = RelationId(value = "triggers")
private val OWNS = RelationId(value = "owns")

private fun record(
    id: TypeDefinitionId,
    form: RecordForm = RecordForm.CONCRETE,
    generic: Boolean = false,
    vararg parents: TypeDefinitionId,
): TypeDefinition {
    val parameter = TypeParameter(key = ParameterKey(owner = id, index = 0), name = "T", bounds = emptyList(), derived = false)
    return TypeDefinition
        .partial(id = id, representation = RepresentationTemplate.createRecord(fields = emptyList(), form = form))
        .copy(
            parameters = if (generic) listOf(parameter) else emptyList(),
            parents = parents.map { NamedTypeTemplate(definition = it, arguments = emptyList()) },
        )
}

/** What declared outputs mean for resources, and where links from a draft or a publication take them. */
val DeclaredChainsTest by testSuite {
    val text = ScalarKind.TEXT.use
    val boolean = ScalarKind.BOOLEAN.use
    val catalog =
        DefaultCheckedCatalog(
            CatalogGeneration(value = "declared chains"),
            listOf(
                record(REFUSABLE, RecordForm.OPEN),
                record(LISTENER, generic = true, parents = arrayOf(REFUSABLE)),
                record(CHOICE, generic = true, parents = arrayOf(REFUSABLE)),
                record(STEP, parents = arrayOf(REFUSABLE)),
                record(FOLLOWER, generic = true, parents = arrayOf(REFUSABLE)),
                record(CHANGE).copy(
                    representation =
                        RepresentationTemplate.createRecord(
                            fields =
                                listOf("from" to text, "refusal" to boolean).map { (name, type) ->
                                    FieldDeclaration.partial(owner = FieldOwner(definition = CHANGE, name = name), type = type.toTemplate())
                                },
                            form = RecordForm.CONCRETE,
                        ),
                ),
            ),
        )

    fun ofT(owner: TypeDefinitionId) = TypeTemplate.ParameterWrapper(ParameterKey(owner = owner, index = 0))
    val declarations =
        ChainDeclarations(
            relations = setOf(TRIGGERS),
            beginnings = setOf(LISTENER),
            links =
                listOf(
                    LinkDeclaration(REFUSABLE, "refused", listOf(OutputDeclaration("refusal", text.toTemplate()))),
                    LinkDeclaration(LISTENER, "triggers", listOf(OutputDeclaration("event", ofT(LISTENER)))),
                    LinkDeclaration(LISTENER, "refused", listOf(OutputDeclaration("event", ofT(LISTENER)))),
                    LinkDeclaration(CHOICE, "options", listOf(OutputDeclaration("chosen", ofT(CHOICE)))),
                    LinkDeclaration(FOLLOWER, "triggers", emptyList(), records = listOf(ofT(FOLLOWER))),
                    LinkDeclaration(FOLLOWER, "refused", emptyList(), records = listOf(ofT(FOLLOWER))),
                ),
            afterChanges = setOf(LinkField(REFUSABLE, "refused")),
            keep = setOf(KeepDeclaration(REFUSABLE, "changes", "refused")),
        )
    val chains = DeclaredChains(declarations, catalog)

    fun checked(use: TypeUse): CheckedType = (catalog.resolve(use) as Resolution.Ready).value

    fun stop(use: TypeUse) = checked(use).let { ChainStop((use as TypeUse.NamedWrapper).value.definition, it) }

    fun id(name: String) = ResourceId(value = name)

    val refusal = DeclaredOutput("refusal", text)
    val option =
        ValuePath.root
            .field("options")
            .item(ItemId(value = "first"))
            .field("link")
    val resources =
        mapOf(
            id("start").chained to stop(LISTENER.use(listOf(boolean))),
            id("ask").chained to stop(CHOICE.use(listOf(text))),
            id("end").chained to stop(STEP.use()),
        )
    val stored =
        listOf(
            Triple("start", ValuePath.root.field("triggers").item(ItemId(value = "a")), "ask"),
            Triple("ask", option, "end"),
            Triple("ask", ValuePath.root.field("refused").item(ItemId(value = "b")), "end"),
        )

    test("a link gives what its resource's type and the types above it declare, in terms of the resource's own arguments") {
        val event = DeclaredOutput("event", boolean)

        chains.outputs(checked(LISTENER.use(listOf(boolean))), "triggers") shouldBe setOf(event)
        chains.outputs(checked(LISTENER.use(listOf(boolean))), "refused") shouldBe setOf(event, refusal)
        chains.outputs(checked(CHOICE.use(listOf(text))), "options") shouldBe
            setOf(DeclaredOutput("chosen", text))
        chains.outputs(checked(STEP.use()), "triggers") shouldBe emptySet()
    }

    test("a link gives every field of a record its resource's content decides, except one that is called as another output") {
        val follower = checked(FOLLOWER.use(listOf(CHANGE.use())))
        val from = DeclaredOutput("from", text)

        chains.outputs(follower, "triggers") shouldBe setOf(from, DeclaredOutput("refusal", boolean))
        chains.outputs(follower, "refused") shouldBe setOf(refusal, from)
        chains.names(FOLLOWER, follower) shouldBe setOf("refusal", "from")
        chains.names(FOLLOWER, type = null) shouldBe setOf("refusal")
    }

    test("the links of a draft and of its publication lead to the same outputs") {
        val root = CompilationContext(instancePath = InstancePath(segments = emptyList()))

        fun key(name: String) = CompiledResourceKey(source = id(name), context = root)
        val drafted =
            stored.mapNotNull { (source, path, target) ->
                LinkProjection(
                    contract = TRIGGERS,
                    first = id(source),
                    second = id(target),
                    firstLocation = path,
                    secondLocation = null,
                    inlet = null,
                ).chainLink(declarations.relations)
            }
        val published =
            stored.mapNotNull { (source, path, target) ->
                CompiledEdge(
                    source = key(source),
                    target = key(target),
                    origin =
                        CompiledEdgeOrigin.createRelation(
                            relation = TRIGGERS,
                            firstLocation = path,
                            secondLocation = null,
                            inlet = null,
                        ),
                ).chainLink(declarations.relations)
            }

        published shouldBe drafted
        val outputs = chains.analyse(emptyList(), published, resources::get)
        outputs.at(id("start").chained)?.all shouldBe emptyMap()
        outputs.at(id("end").chained)?.all shouldBe
            mapOf(
                ProducedOutput(id("start").chained, DeclaredOutput("event", boolean)) to Presence.Always,
                ProducedOutput(id("ask").chained, DeclaredOutput("chosen", text)) to Presence.Sometimes,
                ProducedOutput(id("ask").chained, refusal) to Presence.Sometimes,
            )
    }

    test("the changes of an entry read what it gave itself, and never its refusal") {
        val links = listOf(ChainLink(id("start").chained, "triggers", id("ask").chained))
        val arriving = checkNotNull(chains.analyse(emptyList(), links, resources::get).at(id("ask").chained))
        val given = chains.given(checked(CHOICE.use(listOf(text))), linked = setOf("options", "refused"))

        fun readable(given: Set<DeclaredOutput>?) = arriving.readable(id("ask").chained, given).map { it.name.output to it.always }

        readable(given = null) shouldBe listOf("event" to true)
        readable(given) shouldBe listOf("chosen" to true, "event" to true)
    }

    test("the changes of an entry read only what every link it can go on through gives") {
        val type = checked(LISTENER.use(listOf(boolean)))
        val event = DeclaredOutput("event", boolean)

        chains.given(type, linked = emptySet()) shouldBe setOf(event)
        chains.given(type, linked = setOf("triggers", "refused")) shouldBe setOf(event)
        chains.given(type, linked = setOf("triggers", "later")) shouldBe emptySet()
        chains.given(type, linked = setOf(null)) shouldBe emptySet()
    }

    test("a condition of a link reads what the links beside it give, and one of the entry itself only what came before") {
        val type = checked(LISTENER.use(listOf(boolean)))
        val event = DeclaredOutput("event", boolean)

        fun given(field: String) = chains.given(type, FormulaPlace.Field(field), linked = setOf("triggers", "refused", "later"))

        given("triggers") shouldBe setOf(event)
        given("refused") shouldBe setOf(event, refusal)
        // These links lead on but give nothing, so an earlier visit's outputs are gone there as well.
        given("later") shouldBe emptySet()
        given("condition") shouldBe null
        chains.given(type, FormulaPlace.Changes, linked = setOf("triggers", "refused")) shouldBe setOf(event)
    }

    test("what the changes of an entry keep goes along every link but the refused ones, unless the entry gives something by that name") {
        val start = id("start").chained
        val left = LeftByChanges(kept = setOf("before", "event"), dropped = emptyMap())
        val keeping = resources + (start to checkNotNull(resources.getValue(start)).copy(left = left))
        val links = listOf(ChainLink(start, "triggers", id("ask").chained), ChainLink(start, "refused", id("end").chained))
        val outputs = chains.analyse(emptyList(), links, keeping::get)

        fun arriving(entry: String) =
            outputs
                .at(id(entry).chained)
                ?.all
                ?.keys
                ?.mapTo(hashSetOf()) { it.output }

        val event = DeclaredOutput("event", boolean)
        arriving("ask") shouldBe setOf(event, DeclaredOutput.kept("before"))
        arriving("end") shouldBe setOf(event, refusal)

        // Its own links read it too, and its changes do not.
        val type = checked(LISTENER.use(listOf(boolean)))

        fun given(place: FormulaPlace) = chains.given(type, place, linked = setOf("triggers", "refused"), left)

        given(FormulaPlace.Field("triggers")) shouldBe setOf(event, DeclaredOutput.kept("before"))
        given(FormulaPlace.Field("refused")) shouldBe setOf(event, refusal)
        given(FormulaPlace.Changes) shouldBe setOf(event)
    }

    test("what the changes of an entry drop is gone behind every link but the refused ones, also for a formula on such a link") {
        val start = id("start").chained
        val left = LeftByChanges(kept = emptySet(), dropped = mapOf(OutputName(start.resource, "event") to true))
        val dropping = resources + (start to checkNotNull(resources.getValue(start)).copy(left = left))
        val links = listOf(ChainLink(start, "triggers", id("ask").chained), ChainLink(start, "refused", id("end").chained))
        val outputs = chains.analyse(emptyList(), links, dropping::get)
        val event = ProducedOutput(start, DeclaredOutput("event", boolean))
        val gone = OutputLoss(setOf(start.resource), certain = true)

        outputs.at(id("ask").chained)?.lossOf(event) shouldBe gone
        outputs.at(id("end").chained)?.lossOf(event) shouldBe null

        val type = checked(LISTENER.use(listOf(boolean)))
        val arriving = checkNotNull(outputs.at(start))

        fun loss(place: FormulaPlace) =
            chains
                .readable(arriving, start, type, place, linked = setOf("triggers", "refused"), left)
                .single { it.name.output == "event" }
                .loss

        loss(FormulaPlace.Field("triggers")) shouldBe gone
        loss(FormulaPlace.Field("refused")) shouldBe null
        loss(FormulaPlace.Changes) shouldBe null
    }

    test("an output that links of one entry give with different types keeps them all, in one order") {
        val start = id("start").chained
        val asText = DeclaredOutput("event", text)
        val asBoolean = DeclaredOutput("event", boolean)

        fun readable(vararg found: DeclaredOutput) =
            AvailableOutputs.NONE.producing(start, found.toSet()).readable(id("end").chained, given = null)

        val conflicting = readable(asText, asBoolean).single()
        conflicting.isConflicting shouldBe true
        (conflicting.others + conflicting.type).toSet() shouldBe setOf(text, boolean)
        readable(asBoolean, asText) shouldBe listOf(conflicting)
        readable(asText).single().isConflicting shouldBe false
    }

    test("a type has the output names of its own links and of the types above it") {
        chains.names(LISTENER, type = null) shouldBe setOf("refusal", "event")
        chains.names(CHOICE, type = null) shouldBe setOf("refusal", "chosen")
        chains.names(STEP, type = null) shouldBe setOf("refusal")
    }

    test("a link of another relation leads no chain, and one only its target stores gives nothing") {
        val owned =
            LinkProjection(
                contract = OWNS,
                first = id("start"),
                second = id("end"),
                firstLocation = ValuePath.root.field("triggers"),
                secondLocation = null,
                inlet = null,
            )
        val backwards = owned.copy(contract = TRIGGERS, firstLocation = null, secondLocation = ValuePath.root.field("from"))

        owned.chainLink(declarations.relations) shouldBe null
        val outputs = chains.analyse(emptyList(), listOfNotNull(backwards.chainLink(declarations.relations)), resources::get)
        outputs.at(id("end").chained)?.all shouldBe emptyMap()
    }

    test("no chain passes an entry that nothing leads to from a beginning, or whose beginning is gone") {
        val links = listOf(ChainLink(id("ask").chained, "options", id("end").chained))
        val gone = links + ChainLink(id("removed").chained, "triggers", id("ask").chained)

        chains.analyse(emptyList(), links, resources::get).at(id("end").chained) shouldBe null
        chains.analyse(emptyList(), gone, resources::get).at(id("end").chained) shouldBe null
        chains.analyse(listOf(id("start").chained), emptyList(), resources::get).at(id("start").chained)?.all shouldBe emptyMap()
    }

    test("a beginning whose type is not chosen yet still begins its chains, and gives nothing") {
        val links = listOf(ChainLink(id("start").chained, "triggers", id("end").chained))
        val unfinished = resources + (id("start").chained to ChainStop(LISTENER, null))

        chains.analyse(emptyList(), links, unfinished::get).at(id("end").chained)?.all shouldBe emptyMap()
    }

    test("links that nothing connects are sequences of their own") {
        val first = ChainLink(id("a").chained, "triggers", id("b").chained)
        val joined = ChainLink(id("c").chained, "triggers", id("b").chained)
        val apart = ChainLink(id("d").chained, "triggers", id("d").chained)

        sequencesOf(listOf(first, joined, apart)) shouldBe
            mapOf(
                id("a").chained to setOf(first, joined),
                id("b").chained to setOf(first, joined),
                id("c").chained to setOf(first, joined),
                id("d").chained to setOf(apart),
            )
    }
}

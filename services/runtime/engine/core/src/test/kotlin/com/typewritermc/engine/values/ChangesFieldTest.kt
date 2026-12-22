package com.typewritermc.engine.values

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.GraphPlacementDefinition
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.VariableDefinition
import com.typewritermc.engine.pages.VariableFields
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.engine.stored.probe
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.formula.ContentReferences
import com.typewritermc.formula.Formula
import com.typewritermc.formula.FormulaReference
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.encodeRow
import com.typewritermc.formula.execution.ledger
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.Because
import com.typewritermc.stored.BecauseDefinition
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.Ref
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.integerScalar
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.IntegerWidth
import java.time.Instant
import kotlin.time.Duration

@OptIn(GeneratedSdkApi::class)
val ChangesFieldTest by testSuite {
    test("native transactions and formula changes share Kotlin record and enum variable rows") {
        val cases =
            listOf(
                GraphPlacementDefinition.id.use() to GraphPlacement(x = 7, y = 9),
                BecauseDefinition.id.use() to Because.Value,
            )
        for ((type, native) in cases) {
            val player = protagonist("alex")
            val fixture = saidEntry("start")
            val source = "saved = saved"
            val expression =
                Formula(
                    source,
                    Regex("saved")
                        .findAll(source)
                        .map {
                            FormulaReference(
                                TextSpan(it.range.first, it.range.last + 1),
                                Ref<ContentReferences.Source, Resource>(ResourceId("saved")),
                            )
                        }.toList(),
                )

            @Suppress("UNCHECKED_CAST")
            val entry = (fixture.value as EventEntry<Said>).copy(changes = Var.Computed(expression))
            val variable =
                PublishedResource(
                    "saved",
                    VariableDefinition.id.use(listOf(skirout.editor.v1.type_catalog.ScalarKind.UNIT.use, type)),
                    Variable<Unit, Any>(Ref(ResourceId("page")), GraphPlacement(), "saved", Var.Value(native)),
                    export = VariableFields.default.path,
                )
            val publication = FormulaPublication(fixture.copy(value = entry), variable).content()
            val values = publication.values
            val codec = StoredCodec(values.catalog, values.bindings)
            val address =
                variableValue(
                    ResourceIdentity<Variable<Unit, Any>>(ResourceId("saved")),
                    Unit,
                )
            val resolved = (values.catalog.resolve(type) as Resolution.Ready).value

            @Suppress("UNCHECKED_CAST")
            val binding = values.bindings.bind(resolved) as NativeBinding<Any>
            val data = binding.encode(native)
            val ledger =
                codec.ledger(values.execution, WriteRun.first(Instant.EPOCH)) {
                    if (it ==
                        codec.wire(address.place)
                    ) {
                        data
                    } else {
                        null
                    }
                }
            ledger.read(address) shouldBe native
            codec.encodeRow(values.execution, address.place, native) shouldBe data
            val graph = EngineGraph(Engine(EngineId("local")), emptyMap(), DemandGrace(Duration.ZERO))
            graph.publish(publication)
            val changes = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, player, Context.EMPTY, graph.reader).changes()
            val result = ledger.evaluate(changes)
            result.refusal shouldBe null
            result.changes[address.place] shouldBe native
        }
    }

    test("a deferred resource field reads the refreshed transactional variable snapshot") {
        val player = protagonist("alex")
        val fixture = saidEntry("start")

        @Suppress("UNCHECKED_CAST")
        val entry =
            (fixture.value as EventEntry<Said>).copy(
                changes = Var.Computed(formula("coins += 1\nresult = shop.value", "coins", "result", "shop")),
            )
        val type = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use

        fun variable(
            id: String,
            default: Int,
        ) = PublishedResource(
            id,
            VariableDefinition.id.use(listOf(skirout.editor.v1.type_catalog.ScalarKind.UNIT.use, type)),
            Variable<Unit, Int>(Ref(ResourceId("page")), GraphPlacement(), id, Var.Value(default)),
            export = VariableFields.default.path,
        )
        val shop =
            com.typewritermc.engine.values.testing
                .definition(
                    "shop",
                    type,
                    Var.Computed<Int, com.typewritermc.formula.DefinitionScope>(formula("coins * 2", "coins")),
                ).copy(export = null)
        val publication = FormulaPublication(fixture.copy(value = entry), variable("coins", 10), variable("result", 0), shop).content()
        val graph = EngineGraph(Engine(EngineId("local")), emptyMap(), DemandGrace(Duration.ZERO))
        graph.publish(publication)
        val changes = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, player, Context.EMPTY, graph.reader).changes()
        val values = publication.values
        val codec = StoredCodec(values.catalog, values.bindings)
        val result = codec.probe(codec.encode(changes), StoredView(emptyMap(), emptyMap(), 0, true), WriteRun.first(Instant.EPOCH), values)
        result.refusal shouldBe null
        result.changes.entries.associate { (place, value) ->
            (place.declaration as com.typewritermc.stored.Declaration.Content).resource.value to value
        } shouldBe mapOf("coins" to 11, "result" to 22)
    }

    test("a protagonist subscription skips a variable requiring a session") {
        val key =
            com.typewritermc.identity.SessionDefinition.id
                .use()
        val coins =
            PublishedResource(
                "coins",
                VariableDefinition.id.use(listOf(key, integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use)),
                Variable<com.typewritermc.identity.Session, Int>(Ref(ResourceId("page")), GraphPlacement(), "coins", Var.Value(10)),
                export = VariableFields.default.path,
            )
        val values = FormulaPublication(saidEntry("start"), coins).content().values
        values.execution.variableQuery(ResourceId("coins"), protagonist("alex")) shouldBe null
    }

    test("reading a guarded changes field captures its address without running the guard") {
        val player = protagonist("alex")
        val fixture = saidEntry("start")

        @Suppress("UNCHECKED_CAST")
        val entry = (fixture.value as EventEntry<Said>).copy(changes = Var.Computed(formula("require(false)")))
        val graph = EngineGraph(Engine(EngineId("local")), emptyMap(), DemandGrace(Duration.ZERO))
        val publication = FormulaPublication(fixture.copy(value = entry)).content()
        graph.publish(publication)
        val instance = com.typewritermc.identity.InstancePath(listOf("group", "red"))
        val candidate = Candidate(ResourceIdentity(ResourceId("start"), instance), entry, 0, player, Context.EMPTY, graph.reader)
        val operation = candidate.changes()
        operation.resource shouldBe "start"
        operation.instance shouldBe instance
        val values = publication.values
        val codec = StoredCodec(values.catalog, values.bindings)
        val captured =
            skirout.editor.v1.typed_value.PortableValue.serializer
                .fromJsonCode(operation.inputs.getValue("protagonist"))
        captured.actualType shouldBe ProtagonistDefinition.id.use()
        codec.write(codec.encode(operation)) shouldBe operation
        values.execution.canRefuse(codec.inputs(codec.encode(operation))) shouldBe true
    }

    test("a global variable keeps a single address when read from a player event") {
        val player = protagonist("alex")
        val fixture = saidEntry("start", Var.Computed(formula("coins > 10", "coins")))

        @Suppress("UNCHECKED_CAST")
        val entry = (fixture.value as EventEntry<Said>).copy(changes = Var.Computed(formula("coins += 1", "coins")))
        val coins =
            PublishedResource(
                "coins",
                VariableDefinition.id.use(
                    listOf(skirout.editor.v1.type_catalog.ScalarKind.UNIT.use, integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use),
                ),
                Variable<Unit, Int>(Ref(ResourceId("page")), GraphPlacement(), "coins", Var.Value(10)),
                export = VariableFields.default.path,
            )
        val publication = FormulaPublication(fixture.copy(value = entry), coins).content()
        val graph = EngineGraph(Engine(EngineId("local")), emptyMap(), DemandGrace(Duration.ZERO))
        graph.publish(publication)
        val operation = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, player, Context.EMPTY, graph.reader).changes()
        val values = publication.values
        val codec = StoredCodec(values.catalog, values.bindings)
        val result =
            codec.probe(
                codec.encode(operation),
                StoredView(emptyMap(), emptyMap(), 0, true),
                WriteRun.first(Instant.EPOCH),
                values,
            )
        result.refusal shouldBe null
        result.changes.values.single() shouldBe 11
        result.changes.keys
            .single()
            .keys shouldBe emptyMap()
        values.execution.variableQuery(ResourceId("coins"), player) shouldBe result.changes.keys.single()
    }

    test("a change reads the published default and binds the variable to its subject") {
        val player = protagonist("alex")
        val fixture = saidEntry("start", Var.Computed(formula("coins > 10", "coins")))

        @Suppress("UNCHECKED_CAST")
        val entry = (fixture.value as EventEntry<Said>).copy(changes = Var.Computed(formula("coins += 1", "coins")))
        val coins =
            PublishedResource(
                "coins",
                VariableDefinition.id.use(listOf(ProtagonistDefinition.id.use(), integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use)),
                Variable<Protagonist, Int>(Ref(ResourceId("page")), GraphPlacement(), "coins", Var.Value(10)),
                export = VariableFields.default.path,
            )
        val publication = FormulaPublication(fixture.copy(value = entry), coins).content()
        val graph = EngineGraph(Engine(EngineId("local")), emptyMap(), DemandGrace(Duration.ZERO))
        graph.publish(publication)
        val operation = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, player, Context.EMPTY, graph.reader).changes()
        val values = publication.values
        val codec = StoredCodec(values.catalog, values.bindings)
        val result =
            codec.probe(
                codec.encode(operation),
                StoredView(emptyMap(), emptyMap(), 0, true),
                WriteRun.first(Instant.EPOCH),
                values,
            )
        result.refusal shouldBe null
        result.changes.values.single() shouldBe 11
        val place = result.changes.keys.single()
        val identity = com.typewritermc.identity.ResourceIdentity<Variable<Protagonist, Int>>(ResourceId("coins"))
        com.typewritermc.engine.pages
            .variableValue(identity, player)
            .place shouldBe place
        values.execution.variableQuery(ResourceId("coins"), player) shouldBe place
        values.execution.variableQuery(ResourceId("start"), player) shouldBe null
        val address = codec.wire(place)
        val data = values.execution.encode(place.declaration as com.typewritermc.stored.Declaration.Content, 11)
        val candidate = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, player, Context.EMPTY, graph.reader)
        graph.followStored(StoredView(mapOf(address to data), emptyMap(), 0, true), setOf(address))
        candidate.condition() shouldBe true
        graph.followStored(StoredView(emptyMap(), emptyMap(), 0, true), setOf(address))
        candidate.condition() shouldBe false
        result.changes.keys
            .single()
            .keys.values
            .single() shouldBe
            com.typewritermc.stored.Owner
                .One(player)
    }
    test("an indirect named export reads the write made earlier in this transaction") {
        val player = protagonist("alex")
        val fixture = saidEntry("start", Var.Computed(formula("coins > 10", "coins")))

        @Suppress("UNCHECKED_CAST")
        val entry =
            (fixture.value as EventEntry<Said>).copy(
                changes = Var.Computed(formula("coins += 1\nrequire(total == 11)", "coins", "total")),
            )
        val coins =
            PublishedResource(
                "coins",
                VariableDefinition.id.use(
                    listOf(skirout.editor.v1.type_catalog.ScalarKind.UNIT.use, integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use),
                ),
                Variable<Unit, Int>(Ref(ResourceId("page")), GraphPlacement(), "coins", Var.Value(10)),
                export = VariableFields.default.path,
            )
        val total =
            com.typewritermc.engine.values.testing.definition(
                "total",
                integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use,
                Var.Computed<Int, com.typewritermc.formula.DefinitionScope>(formula("coins", "coins")),
            )
        val publication = FormulaPublication(fixture.copy(value = entry), coins, total).content()
        val graph = EngineGraph(Engine(EngineId("local")), emptyMap(), DemandGrace(Duration.ZERO))
        graph.publish(publication)
        val operation = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, player, Context.EMPTY, graph.reader).changes()
        val values = publication.values
        val codec = StoredCodec(values.catalog, values.bindings)
        val result =
            codec.probe(
                codec.encode(operation),
                StoredView(emptyMap(), emptyMap(), 0, true),
                WriteRun.first(Instant.EPOCH),
                values,
            )
        result.refusal shouldBe null
        result.changes.values.single() shouldBe 11
        result.changes.keys
            .single()
            .keys shouldBe emptyMap()
        values.execution.variableQuery(ResourceId("coins"), player) shouldBe result.changes.keys.single()
    }
}

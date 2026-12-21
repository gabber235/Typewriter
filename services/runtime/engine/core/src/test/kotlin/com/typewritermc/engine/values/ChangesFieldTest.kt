package com.typewritermc.engine.values

import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.VariableDefinition
import com.typewritermc.engine.pages.VariableFields
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.engine.stored.probe
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.stored.StoredCodec
import com.typewritermc.types.Ref
import com.typewritermc.types.integerScalar
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.IntegerWidth
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.formula.Var
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlin.time.Duration

@OptIn(GeneratedSdkApi::class)
val ChangesFieldTest by testSuite {
    test("reading a guarded changes field captures its address without running the guard") {
        val player = protagonist("alex")
        val fixture = saidEntry("start")
        @Suppress("UNCHECKED_CAST")
        val entry = (fixture.value as EventEntry<Said>).copy(changes = Var.Computed(formula("require(false)")))
        val graph = EngineGraph(Engine(EngineId("local")), emptyMap(), Duration.ZERO)
        graph.publish(FormulaPublication(fixture.copy(value = entry)).content())
        val candidate = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, player, Context.EMPTY, graph.reader)
        val operation = candidate.changes()
        operation.resource shouldBe "start"
        operation.protagonist shouldBe player
        operation.guarded shouldBe true
    }

    test("a global variable keeps a single address when read from a player event") {
        val player = protagonist("alex")
        val fixture = saidEntry("start", Var.Computed(formula("coins > 10", "coins")))
        @Suppress("UNCHECKED_CAST")
        val entry = (fixture.value as EventEntry<Said>).copy(changes = Var.Computed(formula("coins += 1", "coins")))
        val coins = PublishedResource(
            "coins",
            VariableDefinition.id.use(listOf(skirout.editor.v1.type_catalog.ScalarKind.UNIT.use, integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use)),
            Variable<Unit, Int>(Ref(ResourceId("page")), GraphPlacement(), "coins", Var.Value(10)),
            export = VariableFields.default.path,
        )
        val publication = FormulaPublication(fixture.copy(value = entry), coins).content()
        val graph = EngineGraph(Engine(EngineId("local")), emptyMap(), Duration.ZERO)
        graph.publish(publication)
        val operation = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, player, Context.EMPTY, graph.reader).changes()
        val values = publication.values
        val codec = StoredCodec(values.catalog, values.bindings)
        val result = codec.probe(codec.encode(operation), StoredView(emptyMap(), emptyMap(), 0, true), values)
        result.refusal shouldBe null
        result.changes.values.single() shouldBe 11
        result.changes.keys.single().keys shouldBe emptyMap()
    }

    test("a change reads the published default and binds the variable to its subject") {
        val player = protagonist("alex")
        val fixture = saidEntry("start", Var.Computed(formula("coins > 10", "coins")))
        @Suppress("UNCHECKED_CAST")
        val entry = (fixture.value as EventEntry<Said>).copy(changes = Var.Computed(formula("coins += 1", "coins")))
        val coins = PublishedResource(
            "coins",
            VariableDefinition.id.use(listOf(ProtagonistDefinition.id.use(), integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use)),
            Variable<Protagonist, Int>(Ref(ResourceId("page")), GraphPlacement(), "coins", Var.Value(10)),
            export = VariableFields.default.path,
        )
        val publication = FormulaPublication(fixture.copy(value = entry), coins).content()
        val graph = EngineGraph(Engine(EngineId("local")), emptyMap(), Duration.ZERO)
        graph.publish(publication)
        val operation = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, player, Context.EMPTY, graph.reader).changes()
        val values = publication.values
        val codec = StoredCodec(values.catalog, values.bindings)
        val result = codec.probe(codec.encode(operation), StoredView(emptyMap(), emptyMap(), 0, true), values)
        result.refusal shouldBe null
        result.changes.values.single() shouldBe 11
        val place = result.changes.keys.single()
        val identity = com.typewritermc.identity.ResourceIdentity<Variable<Protagonist, Int>>(ResourceId("coins"))
        com.typewritermc.engine.pages.variableValue(identity, player).place shouldBe place
        val address = codec.wire(place)
        val data = values.execution.encode(place.declaration as com.typewritermc.stored.Declaration.Content, 11)
        val candidate = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, player, Context.EMPTY, graph.reader)
        graph.followStored(StoredView(mapOf(address to data), emptyMap(), 0, true), setOf(address))
        candidate.condition() shouldBe true
        graph.followStored(StoredView(emptyMap(), emptyMap(), 0, true), setOf(address))
        candidate.condition() shouldBe false
        result.changes.keys.single().keys.values.single() shouldBe com.typewritermc.stored.Owner.One(player)
    }
}

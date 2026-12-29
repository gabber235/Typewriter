package com.typewritermc.engine.stored

import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.StoredRows
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.stored.StoredKey
import skirout.editor.v1.stored.StoredKeyValue
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValuePath
import kotlin.time.Duration

val StoredGraphTest by testSuite {
    test("an unloaded fact cannot be mistaken for absence and a disconnected fact becomes pending again") {
        val place =
            StoredPlace(
                declaration = StoredDeclaration.DeclaredWrapper("coins"),
                keys = emptyList(),
                path = ValuePath(segments = emptyList()),
                holding = null,
            )
        val graph = EngineGraph(Engine(EngineId("game")), emptyMap(), DemandGrace(Duration.ZERO))
        shouldThrow<NotLoaded> { graph.read(StoredRows(place)) }
        graph.followStored(StoredView(emptyMap(), emptyMap(), 0, true), setOf(place))
        graph.read(StoredRows(place)) shouldBe emptyMap()
        graph.followStored(StoredView(mapOf(place to DataValue.BooleanWrapper(true)), emptyMap(), 0, true), setOf(place))
        graph.read(StoredRows(place))[place] shouldBe DataValue.BooleanWrapper(true)
        graph.followStored(StoredView(mapOf(place to DataValue.BooleanWrapper(true)), emptyMap(), 0, false), setOf(place))
        shouldThrow<NotLoaded> { graph.read(StoredRows(place)) }
    }

    test("a query for a value is answered from the rows of its keys, with those that hold it alone") {
        fun row(player: String) =
            StoredPlace(
                declaration = StoredDeclaration.DeclaredWrapper("team"),
                keys = listOf(StoredKey(role = "player", value = StoredKeyValue.OneWrapper(DataValue.StringValueWrapper(player)))),
                path = ValuePath(segments = emptyList()),
                holding = null,
            )
        val (red, blue) = DataValue.StringValueWrapper("red") to DataValue.StringValueWrapper("blue")
        val every = row("first").copy(keys = emptyList())
        val rows = mapOf(row("first") to red, row("second") to blue)
        val graph = EngineGraph(Engine(EngineId("game")), emptyMap(), DemandGrace(Duration.ZERO))
        graph.followStored(StoredView(rows, emptyMap(), 0, true), setOf(every))
        graph.read(StoredRows(every)) shouldBe rows
        graph.read(StoredRows(every.copy(holding = red))) shouldBe mapOf(row("first") to red)

        graph.followStored(StoredView(rows, emptyMap(), 0, true), setOf(every.copy(holding = red)))
        shouldThrow<NotLoaded> { graph.read(StoredRows(every)) }
        shouldThrow<NotLoaded> { graph.read(StoredRows(every.copy(holding = blue))) }
    }
}

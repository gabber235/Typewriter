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
}

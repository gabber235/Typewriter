package com.typewritermc.engine.values

import com.typewritermc.authoring.root
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.formula.graph.DemandListener
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValuePath
import kotlin.time.Duration

val ColdReadTest by testSuite {
    val place = StoredPlace(declaration = StoredDeclaration.DeclaredWrapper("coins"), keys = emptyList(), path = ValuePath.root)

    test("a cold read suspends in place and releases its demand after the value arrives") {
        coroutineScope {
            val wanted = mutableSetOf<StoredRows>()
            val graph = EngineGraph(Engine(EngineId("game")), emptyMap(), Duration.ZERO, DemandListener { opened, closed ->
                wanted += opened.filterIsInstance<StoredRows>()
                wanted -= closed.filterIsInstance<StoredRows>().toSet()
            })
            var effects = 0
            val caller = async(start = CoroutineStart.UNDISPATCHED) {
                effects++
                val value = graph.await(StoredRows(place))[place]
                effects++
                value
            }
            caller.isCompleted shouldBe false
            wanted shouldBe setOf(StoredRows(place))
            effects shouldBe 1
            graph.followStored(StoredView(mapOf(place to DataValue.BooleanWrapper(true)), emptyMap(), 0, true), setOf(place))
            caller.await() shouldBe DataValue.BooleanWrapper(true)
            effects shouldBe 2
            graph.expire()
            wanted shouldBe emptySet()
        }
    }

    test("cancelling a cold reader releases its demand without waiting for the remote value") {
        coroutineScope {
            val wanted = mutableSetOf<StoredRows>()
            val graph = EngineGraph(Engine(EngineId("game")), emptyMap(), Duration.ZERO, DemandListener { opened, closed ->
                wanted += opened.filterIsInstance<StoredRows>()
                wanted -= closed.filterIsInstance<StoredRows>().toSet()
            })
            val caller = async(start = CoroutineStart.UNDISPATCHED) { graph.await(StoredRows(place)) }
            caller.cancelAndJoin()
            graph.expire()
            wanted shouldBe emptySet()
        }
    }
}

package com.typewritermc.engine.values

import com.typewritermc.authoring.root
import com.typewritermc.engine.events.DemandGrace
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
    val place =
        StoredPlace(declaration = StoredDeclaration.DeclaredWrapper("coins"), keys = emptyList(), path = ValuePath.root, holding = null)

    test("a closed gate releases a suspended prerequisite even when the missing input never arrives") {
        coroutineScope {
            val graph = EngineGraph(Engine(EngineId("game")), emptyMap(), DemandGrace(Duration.ZERO))

            fun gate(open: Boolean) {
                val rows = mapOf(place to DataValue.BooleanWrapper(open))
                graph.followStored(StoredView(rows, emptyMap(), 0, true), rows.keys)
            }
            gate(true)
            val caller =
                async(start = CoroutineStart.UNDISPATCHED) {
                    graph.resolveInputs {
                        if (graph.await(StoredRows(place))[place] == DataValue.BooleanWrapper(true)) {
                            kotlinx.coroutines.awaitCancellation()
                        }
                        false
                    }
                }
            caller.isCompleted shouldBe false
            gate(false)
            kotlinx.coroutines.withTimeout(1500L) { caller.await() } shouldBe false
        }
    }

    test("input resolution retries a stale earlier answer but never repeats the action") {
        coroutineScope {
            val graph = EngineGraph(Engine(EngineId("game")), emptyMap(), DemandGrace(Duration.ZERO))
            val second = place.copy(declaration = StoredDeclaration.DeclaredWrapper("level"))
            val before = DataValue.BooleanWrapper(false)
            val after = DataValue.BooleanWrapper(true)
            graph.followStored(StoredView(mapOf(place to before), emptyMap(), 0, true), setOf(place))
            var attempts = 0
            var effects = 0
            val caller =
                async(start = CoroutineStart.UNDISPATCHED) {
                    val answer =
                        graph.resolveInputs {
                            attempts++
                            graph.await(StoredRows(place))[place] to graph.await(StoredRows(second))[second]
                        }
                    effects++
                    answer
                }
            caller.isCompleted shouldBe false
            val rows = mapOf(place to after, second to after)
            graph.followStored(StoredView(rows, emptyMap(), 0, true), rows.keys)
            caller.await() shouldBe (after to after)
            attempts shouldBe 2
            effects shouldBe 1
        }
    }

    test("a cold read suspends in place and releases its demand after the value arrives") {
        coroutineScope {
            val wanted = mutableSetOf<StoredRows>()
            val graph =
                EngineGraph(
                    Engine(EngineId("game")),
                    emptyMap(),
                    DemandGrace(Duration.ZERO),
                    DemandListener { opened, closed ->
                        wanted += opened.filterIsInstance<StoredRows>()
                        wanted -= closed.filterIsInstance<StoredRows>().toSet()
                    },
                )
            var effects = 0
            val caller =
                async(start = CoroutineStart.UNDISPATCHED) {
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
            val graph =
                EngineGraph(
                    Engine(EngineId("game")),
                    emptyMap(),
                    DemandGrace(Duration.ZERO),
                    DemandListener { opened, closed ->
                        wanted += opened.filterIsInstance<StoredRows>()
                        wanted -= closed.filterIsInstance<StoredRows>().toSet()
                    },
                )
            val caller = async(start = CoroutineStart.UNDISPATCHED) { graph.await(StoredRows(place)) }
            caller.cancelAndJoin()
            graph.expire()
            wanted shouldBe emptySet()
        }
    }
}

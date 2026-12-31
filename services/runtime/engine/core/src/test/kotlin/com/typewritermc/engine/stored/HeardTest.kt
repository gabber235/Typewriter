package com.typewritermc.engine.stored

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.VariableChanged
import com.typewritermc.engine.events.VariableEventEntry
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.events.EventKey
import com.typewritermc.events.Origin
import com.typewritermc.events.Outcome
import com.typewritermc.events.Sink
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toSkir
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import skirout.editor.v1.compiled_content.InstancePath
import skirout.editor.v1.stored.StoredOutcome
import skirout.editor.v1.type_catalog.DataValue

private fun sold(x: Int) =
    VariableEventEntry<Any, Int>(
        page = Ref(ResourceId("sequence")),
        name = "sold",
        placement = GraphPlacement(x = x),
        variable = Ref(ResourceId("sales")),
    )

/** What a player's own server hears of the work the realm did for an event of that player. */
@OptIn(ExperimentalCoroutinesApi::class)
val HeardTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")
    val before = sold(x = 0)
    val after = sold(x = 3)

    // A key of the event as it was stays open for a while beside the one of how it is now.
    for ((what, open, published, told) in listOf(
        Case("is the same", setOf(before), before, 1),
        Case("changed, before its new key opened", setOf(before), after, 1),
        Case("changed, while both keys are open", setOf(before, after), after, 1),
        Case("is gone", setOf(before), null, 0),
    )) {
        test("an event that $what is told to its player $told times") {
            runTest {
                val outcomes = MutableSharedFlow<StoredOutcome>(extraBufferCapacity = 1)
                val heard = mutableListOf<Protagonist?>()
                val sink =
                    object : Sink<VariableChanged<*>> {
                        override fun decide(
                            event: VariableChanged<*>,
                            origin: Origin?,
                            apply: (Outcome<VariableChanged<*>>) -> Unit,
                        ) {
                            heard += event.protagonist
                        }
                    }
                val source =
                    Heard(backgroundScope, outcomes, { published }, { DataValue.StringValueWrapper(it.toString()) }, starts = null)
                        .source(VariableChanged::class, VariableEventEntry::class, ::VariableChanged)
                source.open(sink).changed(open.flatMapTo(linkedSetOf()) { listOf(EventKey(alex, it), EventKey(sam, it)) }, emptySet())
                runCurrent()
                outcomes.tryEmit(
                    StoredOutcome(
                        change = 1,
                        entry = ResourceId("sold").toSkir(),
                        owner = DataValue.StringValueWrapper(alex.toString()),
                        refused = null,
                        given = emptyList(),
                        path = InstancePath(segments = emptyList()),
                    ),
                )
                runCurrent()
                heard shouldBe List(told) { alex }
            }
        }
    }
}

private data class Case(
    val what: String,
    val open: Set<VariableEventEntry<Any, Int>>,
    val published: VariableEventEntry<Any, Int>?,
    val told: Int,
)

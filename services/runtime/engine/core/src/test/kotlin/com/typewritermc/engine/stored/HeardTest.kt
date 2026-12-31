package com.typewritermc.engine.stored

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.VariableChanged
import com.typewritermc.engine.events.VariableEventEntry
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.events.EventKey
import com.typewritermc.events.Origin
import com.typewritermc.events.Outcome
import com.typewritermc.events.Sink
import com.typewritermc.identity.ResourceIdentity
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
import com.typewritermc.identity.InstancePath as PathInBook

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
    val id = ResourceIdentity<Entry>(ResourceId("sold"))

    /** What is heard of an outcome for alex of the event [of], while the event sold is served to alex, sam and nobody. */
    fun heard(of: ResourceIdentity<Entry>): List<VariableChanged<*>> {
        val heard = mutableListOf<VariableChanged<*>>()
        runTest {
            val outcomes = MutableSharedFlow<StoredOutcome>(extraBufferCapacity = 1)
            val sink =
                object : Sink<VariableChanged<*>> {
                    override fun decide(
                        event: VariableChanged<*>,
                        origin: Origin?,
                        apply: (Outcome<VariableChanged<*>>) -> Unit,
                    ) {
                        heard += event
                    }
                }
            val serving =
                Heard(backgroundScope, outcomes, { DataValue.StringValueWrapper(it.toString()) }, starts = null)
                    .source(VariableChanged::class, VariableEventEntry::class, ::VariableChanged)
                    .open(sink)
            // A creator moves the event, which is told for the same keys.
            for (event in listOf(sold(x = 0), sold(x = 3))) {
                serving.changed(listOf(alex, sam, null).associate { EventKey(it, id) to event }, emptySet())
            }
            runCurrent()
            outcomes.tryEmit(
                StoredOutcome(
                    change = 1,
                    entry = of.resource.toSkir(),
                    owner = DataValue.StringValueWrapper(alex.toString()),
                    refused = null,
                    given = emptyList(),
                    path = InstancePath(segments = of.path.segments),
                ),
            )
            runCurrent()
        }
        return heard
    }

    test("what an event did is told once to its player, with the event as it was published last") {
        heard(id) shouldBe listOf(VariableChanged(sold(x = 3), id, alex))
    }

    test("what an equal event in another use of the book did is told to nobody") {
        heard(id.copy(path = PathInBook(listOf("other use")))) shouldBe emptyList()
    }
}

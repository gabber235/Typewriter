package com.typewritermc.extensions.basic.entries.sequence

import com.typewritermc.authoring.of
import com.typewritermc.engine.audiences.FormulaAudienceEntryDefinition
import com.typewritermc.engine.audiences.TriggerAudienceEntryDefinition
import com.typewritermc.engine.events.CalendarEventEntryDefinition
import com.typewritermc.engine.events.CancelableEventEntryDefinition
import com.typewritermc.engine.events.DeadlineEventEntryDefinition
import com.typewritermc.engine.events.EventEntryDefinition
import com.typewritermc.engine.events.LinkDefinition
import com.typewritermc.engine.events.VariableEventEntryDefinition
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.events.WhenServerOff
import com.typewritermc.extensions.basic.entries.sequence.actions.BurnPlayerActionEntryDefinition
import com.typewritermc.extensions.basic.entries.sequence.actions.BurnPlayerAuthoring
import com.typewritermc.extensions.basic.entries.sequence.actions.LinkDraw
import com.typewritermc.extensions.basic.entries.sequence.actions.LinkDrawDefinition
import com.typewritermc.extensions.basic.entries.sequence.actions.RandomGateEntryDefinition
import com.typewritermc.extensions.basic.entries.sequence.actions.SimpleActionEntryDefinition
import com.typewritermc.extensions.basic.entries.sequence.actions.SimpleMessageActionEntryDefinition
import com.typewritermc.extensions.basic.entries.sequence.actions.WeightedLinkDefinition
import com.typewritermc.extensions.basic.entries.sequence.events.IntervalEventEntryDefinition
import com.typewritermc.extensions.basic.events.PlayerChatDefinition
import com.typewritermc.extensions.basic.events.TickSubscriptionDefinition
import com.typewritermc.types.duration
import com.typewritermc.types.integer
import com.typewritermc.types.member
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeId
import skirout.editor.v1.type_catalog.TypeSelection
import kotlin.time.Duration.Companion.seconds

/** An entry added in the editor starts with working values, so a creator only fills in what is theirs to decide. */
val EntryCreationTest by testSuite {
    val catalog =
        FixtureCatalog(
            types =
                listOf(
                    BurnPlayerActionEntryDefinition,
                    IntervalEventEntryDefinition,
                    LinkDrawDefinition,
                    PlayerChatDefinition,
                    RandomGateEntryDefinition,
                    SimpleActionEntryDefinition,
                    SimpleMessageActionEntryDefinition,
                    TickSubscriptionDefinition,
                    WeightedLinkDefinition,
                ),
            rules =
                with(SequenceEntryAuthoring) { listOf(interval, message, randomGate, weightedLink) } + BurnPlayerAuthoring.burn,
        )

    fun create(
        type: TypeDefinitionId,
        selection: TypeSelection = TypeSelection.of(type, emptyMap()),
    ): Map<String, DataValue> = catalog.startingFields(selection)

    /** What a literal field holds, whether or not the field could also be computed. */
    fun Map<String, DataValue>.literal(field: String): DataValue {
        val stored = getValue(field).unwrapNamed()
        return (stored as? DataValue.RecordWrapper)
            ?.value
            ?.fields
            ?.singleOrNull { it.name == "value" }
            ?.value ?: stored
    }

    test("an interval entry starts at once a second, not every tick") {
        create(IntervalEventEntryDefinition.id).literal("interval") shouldBe DataValue.integer(20.toBigInteger())
    }

    test("a link of a random gate can be picked") {
        create(WeightedLinkDefinition.id).literal("weight") shouldBe DataValue.integer(1.toBigInteger())
    }

    test("a new entry runs whenever a chain gets there, and a new link always leads on") {
        for (type in listOf(SimpleActionEntryDefinition.id, RandomGateEntryDefinition.id, LinkDefinition.id)) {
            create(type).literal("condition") shouldBe DataValue.BooleanWrapper(true)
        }
    }

    test("a random gate starts by picking one link") {
        val gate = create(RandomGateEntryDefinition.id)
        gate.literal("amount") shouldBe DataValue.integer(1.toBigInteger())
        val draw = gate.getValue("draw") as DataValue.NamedWrapper
        draw.value.actualType.definition shouldBe LinkDrawDefinition.id.member(LinkDraw.Distinct.name)
    }

    test("a message starts empty") {
        create(SimpleMessageActionEntryDefinition.id).literal("message") shouldBe DataValue.StringValueWrapper("")
    }

    test("a burn lasts a second until the creator says how long") {
        create(BurnPlayerActionEntryDefinition.id).literal("duration") shouldBe DataValue.duration(1.seconds)
    }

    test("an event entry reacts to every occurrence and cancels none") {
        val chat = PlayerChatDefinition.id.use()
        val event = create(EventEntryDefinition.id, TypeSelection.of(EventEntryDefinition.id, mapOf(0 to chat)))
        event.literal("condition") shouldBe DataValue.BooleanWrapper(true)
        val cancelable = create(CancelableEventEntryDefinition.id, TypeSelection.of(CancelableEventEntryDefinition.id, mapOf(0 to chat)))
        cancelable.literal("condition") shouldBe DataValue.BooleanWrapper(true)
        cancelable.literal("cancel") shouldBe DataValue.BooleanWrapper(false)
        create(VariableEventEntryDefinition.id).literal("condition") shouldBe DataValue.BooleanWrapper(true)
    }

    test("a deadline event waits for nothing until the creator says for what") {
        create(DeadlineEventEntryDefinition.id).literal("deadline") shouldBe DataValue.NULL
    }

    test("the links of an event about no player run on any server, and are skipped while none is on") {
        for (event in listOf(VariableEventEntryDefinition.id, DeadlineEventEntryDefinition.id, CalendarEventEntryDefinition.id)) {
            val created = create(event)
            created.getValue("server") shouldBe DataValue.NULL
            val whenOff =
                created
                    .getValue("whenOff")
                    .shouldBeInstanceOf<DataValue.NamedWrapper>()
                    .value.actualType.definition
            whenOff.typeId
                .shouldBeInstanceOf<TypeId.MemberWrapper>()
                .value.name shouldBe WhenServerOff.Skip.name
        }
    }

    test("no entry asks the creator to fill in changes before it can publish") {
        val entries =
            listOf(
                SimpleActionEntryDefinition.id,
                BurnPlayerActionEntryDefinition.id,
                RandomGateEntryDefinition.id,
                IntervalEventEntryDefinition.id,
                VariableEventEntryDefinition.id,
                DeadlineEventEntryDefinition.id,
                CalendarEventEntryDefinition.id,
            )
        for (entry in entries) {
            create(entry).getValue("changes") shouldNotBe DataValue.UNFILLED
        }
    }

    test("an audience entry starts holding everyone, and its trigger counts joining as entering") {
        create(FormulaAudienceEntryDefinition.id).literal("criterion") shouldBe DataValue.BooleanWrapper(true)
        create(TriggerAudienceEntryDefinition.id).literal("fireOnJoin") shouldBe DataValue.BooleanWrapper(true)
    }
}

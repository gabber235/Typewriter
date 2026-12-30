package com.typewritermc.engine.stored

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.root
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.published
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.Candidate
import com.typewritermc.events.EventKey
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.Param
import com.typewritermc.events.RuleInput
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.library.Page
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changed
import com.typewritermc.stored.ChangedEventShape
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Keys
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ValuePath
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.KClass
import kotlin.reflect.typeOf

val StoredSourceSubjectsTest by testSuite {
    test("stored observation subjects follow the declaration's actual key types") {
        val player = protagonist("player")
        val held = setOf<Identity>(player, Session(player, SessionId("session")), Engine(EngineId("engine")))
        PlaytestContentStoredShape().subjects(held) shouldBe setOf(player)
        GlobalObservationShape.subjects(held) shouldBe setOf(null)
        GlobalObservationShape.subjects(emptySet()) shouldBe setOf(null)
        AboutEntryShape.subjects(held) shouldBe setOf(null)
        AboutAnybodyShape.subjects(held) shouldBe held
    }

    test("a stored value that belongs to an entry is followed once for all of them, also while nobody is here") {
        val query = AboutEntryShape.queries(EventKey(null, StoredSubscription("about-entry"))).single()

        query shouldBe Place(AboutEntryShape.declaration, emptyMap(), ValuePath.root)
    }

    test("a handler that takes the entry a stored value names runs for that one only") {
        val told = CopyOnWriteArrayList<String>()
        val subscription = StoredSubscription("mood")
        val handler =
            object : AfterHandler<Changed<Mood>> {
                @Suppress("UNCHECKED_CAST")
                override val event = Changed::class as KClass<Changed<Mood>>
                override val params = listOf(Param.Candidate(typeOf<NpcEntry>()))
                override val subscription = HandlerSubscription.Object(subscription)

                override suspend fun run(
                    event: Changed<Mood>,
                    values: List<Any?>,
                ) {
                    told += "${(values.single() as Candidate<*>).resource.resource.value} is ${event.new.name}"
                }
            }
        EventHarness(MoodShape, ChangedEventShape(), handler).use { events ->
            events.publish(published(NpcEntry("guard")), published(NpcEntry("smith")), published(NpcEntry("baker")))
            val smith = ResourceIdentity<NpcEntry>(ResourceId("smith"))
            events.emit(Changed(subscription, null, Mood(smith, "calm"), Mood(smith, "angry")))
            events.tick()

            told shouldContainExactly listOf("smith is angry")
        }
    }
}

private class NpcEntry(
    override val name: String,
    override val page: Ref<PageElements.Element, Page> = Ref(ResourceId("page")),
    override val placement: GraphPlacement = GraphPlacement(),
) : Entry

/** What [npc] feels. */
private data class Mood(
    val npc: ResourceIdentity<NpcEntry>,
    val name: String,
) : Stored

private object MoodShape : StoredShape<Mood> {
    override val type = typeOf<Mood>()
    override val declaration = Declaration.Declared("mood")
    override val inputs = listOf(RuleInput("npc", typeOf<ResourceIdentity<NpcEntry>>()))

    override fun keys(value: Mood): Keys = mapOf("npc" to Owner.One(value.npc))

    override fun address(keys: Keys) = Place(declaration, keys, ValuePath.root)
}

private data class GlobalObservation(
    val enabled: Boolean,
) : Stored

private object GlobalObservationShape : ObservationShape("global-observation")

/** Belongs to an entry, such as the mood of an NPC. */
private object AboutEntryShape : ObservationShape("about-entry", RuleInput("entry", typeOf<ResourceIdentity<Entry>>()))

/** Belongs to whatever its key says, which can be a player. */
private object AboutAnybodyShape : ObservationShape("about-anybody", RuleInput("of", typeOf<Identity>()))

private abstract class ObservationShape(
    name: String,
    vararg keys: RuleInput,
) : StoredShape<GlobalObservation> {
    override val type = typeOf<GlobalObservation>()
    override val declaration = Declaration.Declared(name)
    override val inputs = keys.toList()

    override fun keys(value: GlobalObservation): Keys = emptyMap()

    override fun address(keys: Keys) = Place(declaration, keys, ValuePath.root)
}

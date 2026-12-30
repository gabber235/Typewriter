package com.typewritermc.engine.stored

import com.typewritermc.authoring.root
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.events.EventKey
import com.typewritermc.events.RuleInput
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Keys
import com.typewritermc.stored.Place
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.StoredSubscription
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ValuePath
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

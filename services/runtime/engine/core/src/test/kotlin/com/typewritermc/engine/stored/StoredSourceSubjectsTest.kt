package com.typewritermc.engine.stored

import com.typewritermc.authoring.root
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Keys
import com.typewritermc.stored.Place
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredShape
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
    }
}

private data class GlobalObservation(
    val enabled: Boolean,
) : Stored

private object GlobalObservationShape : StoredShape<GlobalObservation> {
    override val type = typeOf<GlobalObservation>()
    override val declaration = Declaration.Declared("global-observation")
    override val inputs = emptyList<com.typewritermc.events.RuleInput>()

    override fun keys(value: GlobalObservation): Keys = emptyMap()

    override fun address(keys: Keys) = Place(declaration, keys, ValuePath.root)
}

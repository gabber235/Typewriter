package com.typewritermc.events

import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.testkit.generatedProviders
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlin.reflect.KClass

val CoreEventsTest by testSuite {
    val steve = Protagonist(PrincipalId(PrincipalId.MINECRAFT, "steve"))
    val session = Session(steve, SessionId("steve-connection"))
    val noDependencies =
        object : EnginePartDependencies {
            override fun <T : Any> get(type: KClass<T>): T = error("An event shape asks for nothing, not ${type.simpleName}.")
        }

    @Suppress("UNCHECKED_CAST")
    val shapes =
        generatedProviders<EnginePartProvider>(GeneratedProviderKind.EnginePart)
            .filter { EventShape::class in it.binds }
            .map { it.create(noDependencies) as EventShape<Event> }
            .associateBy<EventShape<Event>, KClass<*>> { it.event }

    test("each core session event is about its session or protagonist") {
        listOf(
            SessionArrived(session) to session,
            ProtagonistJoined(steve) to steve,
            ProtagonistLeft(steve) to steve,
        ).forEach { (event, subject) ->
            shapes.getValue(event::class).subject(event) shouldBe subject
        }
    }
}

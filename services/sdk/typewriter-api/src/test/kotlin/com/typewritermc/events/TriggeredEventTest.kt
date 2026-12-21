package com.typewritermc.events

import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.elements.Entry
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.library.Page
import com.typewritermc.library.PageElements
import com.typewritermc.testkit.generatedProviders
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlin.reflect.KClass

val TriggeredEventTest by testSuite {
    val steve = Protagonist(PrincipalId(PrincipalId.MINECRAFT, "steve"))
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

    test("a fired step is about the identity its chain runs for") {
        val greeting =
            object : Entry {
                override val page = Ref<PageElements.Element, Page>(ResourceId("page"))
                override val name = "greeting"
                override val placement = GraphPlacement()
            }
        val fired = TriggeredEvent(ResourceIdentity(ResourceId("greeting")), greeting, steve)

        shapes.getValue(TriggeredEvent::class).subject(fired) shouldBe steve
    }
}

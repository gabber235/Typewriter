@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.presentation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.events.Event
import com.typewritermc.expression.Expr
import com.typewritermc.expression.ExpressionFactory
import com.typewritermc.expression.MissingPolicy
import com.typewritermc.expression.field
import com.typewritermc.expression.input
import com.typewritermc.expression.literal
import com.typewritermc.expression.orElse
import com.typewritermc.live.Live
import com.typewritermc.testkit.elementsOf
import com.typewritermc.types.ResourceId
import com.typewritermc.types.ResourceIdDefinition
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.qualified
import com.typewritermc.types.template
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.presentation.LiveCardinality
import skirout.editor.v1.presentation.PickReaction
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate

private val MOOD = TypeDefinitionId.qualified("test", "Mood")

private val PICKED = TypeDefinitionId.qualified("test", "Picked")

private interface Mood : Live

private interface Picked : Event

private class Fields(
    val value: Expr<*, out MissingPolicy>,
)

private object FieldsFactory : ExpressionFactory<Fields> {
    override val scope = Fields::class

    override fun create(value: Expr<*, out MissingPolicy>) = Fields(value)
}

private object PickedEvent : PickableEvent<Fields> {
    override val definition = record(PICKED, "word" to ScalarKind.TEXT.template, "resource" to ResourceIdDefinition.id.template())
    override val eventExpressions = FieldsFactory
}

val PresentationLiveTest by testSuite {
    val title = input<String>(CONFIGURED_VALUE).field<String>("title")
    val types =
        listOf(
            record(MOOD, "player" to ScalarKind.TEXT.template, "word" to ScalarKind.TEXT.template),
            PickedEvent.definition,
            ResourceIdDefinition.definition,
        )

    fun build(content: PresentationBuildScope.() -> Unit) = build(types) { it.content() }

    test("a watch of one value binds the value in present and the reason in unavailable") {
        val result =
            build {
                watch(LiveValueKey<Mood, Fields>(MOOD, mapOf("player" to title), FieldsFactory)) {
                    present { mood -> text(mood.value.field<String>("word").orElse(literal(""))) }
                    absent { text(literal("none")) }
                    unavailable { reason -> text(reason) }
                }
            }

        val live =
            result.layout
                .elementsOf<PresentationElement.LiveWrapper>()
                .single()
                .value
        live.type shouldBe MOOD
        live.keys.map { it.name } shouldBe listOf("player")
        live.cardinality shouldBe LiveCardinality.ONE
        live.valueBinding.type shouldBe MOOD.template(emptyList())
        live.reasonBinding.type shouldBe ScalarKind.TEXT.template
        live.loading shouldBe null
        result.dependencies.types shouldContainAll listOf(MOOD.use())
    }

    test("a watch of all values binds a list and repeats a body for each of them") {
        val live =
            build {
                watch(LiveValuesKey<Mood, Fields>(MOOD, emptyMap(), FieldsFactory)) {
                    each { mood -> text(mood.value.field<String>("word").orElse(literal(""))) }
                    absent { text(literal("none")) }
                }
            }.layout
                .elementsOf<PresentationElement.LiveWrapper>()
                .single()
                .value

        live.cardinality shouldBe LiveCardinality.ALL
        live.valueBinding.type shouldBe StandardTypes.list.template(listOf(MOOD.template(emptyList())))
        live.present
            .elementsOf<PresentationElement.RepeatedWrapper>()
            .single()
            .value.itemBinding.type shouldBe MOOD.template(emptyList())
    }

    test("a key of another type than its field fails the build") {
        shouldThrow<IllegalArgumentException> {
            build {
                watch(LiveValueKey<Mood, Fields>(MOOD, mapOf("player" to literal(true)), FieldsFactory)) { absent { } }
            }
        }.message shouldContain "incompatible_expression_result_type"
    }

    test("a watch must say what it shows and what it shows without a value") {
        val key = LiveValueKey<Mood, Fields>(MOOD, mapOf("player" to title), FieldsFactory)

        shouldThrow<IllegalArgumentException> { build { watch(key) { absent { } } } }.message shouldContain "present"
        shouldThrow<IllegalArgumentException> { build { watch(key) { present { } } } }.message shouldContain "absent"
    }

    test("a pick handler reads the picked event and carries only its reaction") {
        val result =
            build {
                picks {
                    on(PickedEvent) { pick -> navigate(pick.value.field<ResourceId>("resource")) }
                }
            }

        val handler =
            result.layout
                .elementsOf<PresentationElement.PicksWrapper>()
                .single()
                .value.handlers
                .single()
        handler.event shouldBe PICKED
        handler.eventBinding.type shouldBe PICKED.template(emptyList())
        handler.reaction.shouldBeInstanceOf<PickReaction.NavigateWrapper>()
        result.dependencies.types shouldContainAll listOf(PICKED.use())
    }

    test("one event has one handler, and a pick element has at least one") {
        shouldThrow<IllegalArgumentException> {
            build {
                picks {
                    on(PickedEvent) { notify(literal("one")) }
                    on(PickedEvent) { notify(literal("two")) }
                }
            }
        }.message shouldContain "one handler"
        shouldThrow<IllegalArgumentException> { build { picks { } } }.message shouldContain "at least one"
    }
}

private fun record(
    id: TypeDefinitionId,
    vararg fields: Pair<String, TypeTemplate>,
) = TypeDefinition.partial(
    id = id,
    representation =
        RepresentationTemplate.createRecord(
            fields = fields.map { (name, type) -> FieldDeclaration.partial(owner = FieldOwner(definition = id, name = name), type = type) },
            form = RecordForm.CONCRETE,
        ),
)

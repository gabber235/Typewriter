@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.presentation

import com.typewritermc.authoring.BoundPath
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.field
import com.typewritermc.authoring.root
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.discovery.GeneratedTypeProvider
import com.typewritermc.events.Event
import com.typewritermc.expression.Expr
import com.typewritermc.expression.MayBeMissing
import com.typewritermc.expression.literal
import com.typewritermc.formula.Var
import com.typewritermc.formula.varOf
import com.typewritermc.testkit.definitions
import com.typewritermc.testkit.elementsOf
import com.typewritermc.testkit.generatedProviders
import com.typewritermc.testkit.ready
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.DefaultCheckedCatalog
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.namedUse
import com.typewritermc.types.qualified
import com.typewritermc.types.template
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.editor.v1.action.EditorAction
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.consequence.Recovery
import skirout.editor.v1.expression.ExpressionInput
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.presentation.ButtonElement
import skirout.editor.v1.presentation.HeaderItem
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValuePath

private val ASKED = TypeDefinitionId.qualified("test", "Asked")
private val GREETING = TypeDefinitionId.qualified("test", "Greeting")
private val CARD = TypeDefinitionId.qualified("test", "Card")
private val GREETING_ASKED = TypeDefinitionId.qualified("test", "GreetingAsked")

private interface Asked : Event

private class GreetingAskedAction(
    into: Expr<BoundPath<Any>, MayBeMissing>,
) : EventAction<Asked>(GREETING_ASKED, listOf(EventActionField("into", into)))

private class AskedAction(
    into: Expr<BoundPath<String>, MayBeMissing>,
) : EventAction<Asked>(ASKED, listOf(EventActionField("into", into)))

/** A button that asks a server to fill a field, and the smaller actions beside it. */
val ButtonActionsTest by testSuite {
    val definitions =
        definitions {
            record(ASKED) {
                field("into", StandardTypes.BoundPath.id.template(listOf(ScalarKind.TEXT.template)))
            }
            record(GREETING_ASKED) {
                field("into", StandardTypes.BoundPath.id.template(listOf(GREETING.template())))
            }
            record(CARD, form = RecordForm.OPEN)
            record(GREETING, parents = listOf(CARD.namedTemplate())) {
                field("title", ScalarKind.TEXT.template)
                field("count", ScalarKind.BOOLEAN.template)
                field("message", varOf(ScalarKind.TEXT.use).toTemplate())
            }
        }
    val framework =
        generatedProviders<GeneratedTypeProvider>(GeneratedProviderKind.Type)
            .map(GeneratedTypeProvider::definition)
            .distinctBy(TypeDefinition::id)
    val catalog = DefaultCheckedCatalog(CatalogGeneration(value = "buttons"), StandardTypes.definitions + framework + definitions)

    fun button(
        shown: TypeDefinitionId = GREETING,
        content: PresentationBuildScope.() -> Unit,
    ): ButtonElement =
        DefaultPresentationRuntime()
            .build(PresentationBuildBinding(catalog.ready(shown.use()).presentationTemplate(), PresentationRole.INSPECTOR)) { it.content() }
            .layout
            .elementsOf<PresentationElement.ButtonWrapper>()
            .single()
            .value

    fun EditorAction.place(): ExpressionNode =
        (this as EditorAction.EmitWrapper)
            .value.fields
            .single()
            .value

    fun textPlace(field: String) =
        ExpressionNode.createBoundPath(
            input = ExpressionInput(binding = CONFIGURED_VALUE, path = ValuePath.root.field(field)),
            type = ScalarKind.TEXT.template,
        )

    test("an action names the place it fills: a field, or a Var field for the value it takes") {
        val plain =
            button {
                val title: PresentedField<String, TextControl> = field("title", TextControl::class)
                button(literal("Fill"), emit(AskedAction(title.input.boundPath())))
            }
        val computed =
            button {
                val message: PresentedField<Var<String, Unit>, Control> = field("message", Control::class)
                button(literal("Fill"), emit(AskedAction(message.input.boundPath())))
            }

        plain.action.place() shouldBe textPlace("title")
        computed.action.place() shouldBe textPlace("message")
    }

    test("a presentation of a value names the place of that whole value, wherever it is shown") {
        val built = button { button(literal("Fill"), emit(GreetingAskedAction(boundPath()))) }

        built.action.place() shouldBe
            ExpressionNode.createBoundPath(
                input = ExpressionInput(binding = CONFIGURED_VALUE, path = ValuePath.root),
                type = GREETING.template(),
            )
    }

    test("an event that makes one kind of an open type names the place for that kind, where the place takes it") {
        fun PresentationBuildScope.fill(kind: TypeDefinitionId) =
            button(literal("Fill"), emit(GreetingAskedAction(boundPath<Any>().narrowedTo(kind.namedUse()))))

        button(shown = CARD) { fill(GREETING) }.action.place() shouldBe
            ExpressionNode.createBoundPath(
                input = ExpressionInput(binding = CONFIGURED_VALUE, path = ValuePath.root),
                type = GREETING.template(),
            )
        shouldThrow<IllegalArgumentException> { button(shown = ASKED) { fill(GREETING) } }
            .message shouldContain "invalid_operand_type"
    }

    test("a place of another type than the event fills fails the build") {
        shouldThrow<IllegalArgumentException> {
            button {
                // The claimed type is wrong, as only a cast or generated code can make it.
                val count: PresentedField<String, TextControl> = field("count", TextControl::class)
                button(literal("Fill"), emit(AskedAction(count.input.boundPath())))
            }
        }.message shouldContain "incompatible_expression_result_type"
    }

    test("secondary actions keep their order beside the primary one and need their own ids") {
        fun ButtonScope.clear(
            id: String,
            into: Expr<BoundPath<String>, MayBeMissing>,
        ) = secondary(id, icon = literal("lucide:x"), label = literal("Clear"), action = emit(AskedAction(into)))

        val built =
            button {
                val title: PresentedField<String, TextControl> = field("title", TextControl::class)
                button(literal("Fill"), emit(AskedAction(title.input.boundPath()))) {
                    clear("first", title.input.boundPath())
                    clear("second", title.input.boundPath())
                }
            }

        built.secondary.map { it.actionId } shouldBe listOf("first", "second")
        built.secondary.map { it.action.place() } shouldBe List(2) { textPlace("title") }
        shouldThrow<IllegalArgumentException> {
            button {
                val title: PresentedField<String, TextControl> = field("title", TextControl::class)
                button(literal("Fill"), emit(AskedAction(title.input.boundPath()))) {
                    repeat(2) { clear("same", title.input.boundPath()) }
                }
            }
        }.message shouldContain "Action identifiers"
    }

    test("everything that can be pressed tells the consequence its action carries") {
        val binding = PresentationBuildBinding(catalog.ready(GREETING.use()).presentationTemplate(), PresentationRole.INSPECTOR)
        val consequence = forGood("Every player starts over.") afterReading "Read this"
        val nodes =
            DefaultPresentationRuntime()
                .build(binding) { scope ->
                    val title: PresentedField<String, TextControl> = scope.field("title", TextControl::class)
                    val wipe = emit(AskedAction(title.input.boundPath())) withConsequence consequence
                    val header: HeaderScope.() -> Unit = {
                        button(HeaderItemId("wipe")) {
                            icon(literal("lucide:x"))
                            label(literal("Wipe"))
                            action(wipe)
                        }
                        toggle(HeaderItemId("switch")) {
                            label(literal("Wipe"))
                            checked(literal(true))
                            action(wipe)
                        }
                    }
                    scope.node("all", header = header) {
                        button(literal("Wipe"), wipe) { secondary("wipe", literal("lucide:x"), literal("Wipe"), wipe) }
                        iconButton(literal("lucide:x"), literal("Wipe"), wipe)
                        menu { item("wipe", literal("Wipe"), wipe) }
                    }
                }.layout
                .allNodes()
        val told =
            nodes.flatMap { node ->
                node.header?.items.orEmpty().map { item ->
                    when (item) {
                        is HeaderItem.ButtonWrapper -> item.value.consequence
                        is HeaderItem.BooleanToggleWrapper -> item.value.consequence
                        else -> null
                    }
                } +
                    when (val element = node.element) {
                        is PresentationElement.ButtonWrapper -> {
                            listOf(element.value.consequence) + element.value.secondary.map { it.consequence }
                        }

                        is PresentationElement.IconButtonWrapper -> {
                            listOf(element.value.consequence)
                        }

                        is PresentationElement.MenuWrapper -> {
                            element.value.items.map { it.consequence }
                        }

                        else -> {
                            emptyList()
                        }
                    }
            }

        told shouldBe
            List(6) {
                skirout.editor.v1.consequence.Consequence(
                    outcome = literal("Every player starts over.").toNode(),
                    recovery = Recovery.NEVER,
                    readFirst = literal("Read this").toNode(),
                )
            }
    }

    test("an action that needs no thought tells nothing, and one with a blank outcome is refused") {
        fun PresentationBuildScope.fill(consequence: Consequence?) {
            val title: PresentedField<String, TextControl> = field("title", TextControl::class)
            val action = emit(AskedAction(title.input.boundPath()))
            button(literal("Fill"), if (consequence == null) action else action withConsequence consequence)
        }

        button { fill(null) }.consequence shouldBe null
        button { fill(undoable()) }.consequence?.outcome shouldBe null
        shouldThrow<IllegalArgumentException> { button { fill(forGood(" ")) } }.message shouldContain "cannot be blank"
    }
}

package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.of
import com.typewritermc.elements.Entry
import com.typewritermc.elements.EntryDefinition
import com.typewritermc.engine.events.testing.ChainRun
import com.typewritermc.engine.minecraft.player.HasRichChat
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.engine.minecraft.text.RichTextDefinition
import com.typewritermc.engine.minecraft.text.RichTextNativeBindingFactory
import com.typewritermc.engine.minecraft.text.previewRichTextCapability
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.links
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.extensions.basic.events.ShowRichMessage
import com.typewritermc.extensions.basic.events.ShowRichMessageDefinition
import com.typewritermc.extensions.basic.events.show
import com.typewritermc.formula.Var
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.DefaultPresentationRuntime
import com.typewritermc.presentation.PresentationBuildBinding
import com.typewritermc.presentation.allNodes
import com.typewritermc.presentation.presentationTemplate
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import skirout.editor.v1.action.EditorAction
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeSelection
import kotlin.reflect.typeOf

/** A player who keeps what their chat was sent. */
private class ReadingPlayer : HasRichChat {
    val read = mutableListOf<Any>()

    override fun send(message: String) {
        read += message
    }

    override fun send(message: RichText) {
        read += message
    }
}

private class ReadingPlayerProvider(
    private val player: ReadingPlayer,
) : RuleProvider {
    override val id = "test.reader"
    override val inputs = listOf(RuleInput("protagonist", typeOf<Protagonist>()))
    override val result = typeOf<ReadingPlayer>()
    override val effectful = true

    override fun peek(values: List<Any?>) = RuleAnswer.Ready(player)

    override suspend fun resolve(values: List<Any?>): ReadingPlayer = player
}

/** A rich message reaches the player as rich text, from a chain and from the panel. */
val RichMessageActionEntryTest by testSuite {
    val welcome = RichText("<gold>Welcome")
    val catalog =
        FixtureCatalog(
            types = listOf(RichMessageActionEntryDefinition, RichTextDefinition, ShowRichMessageDefinition),
            bindings = listOf(RichMessageActionEntryNativeBindingFactory, RichTextNativeBindingFactory),
            rules = listOf(RichMessageActionEntryInspector.message),
        )

    test("the action sends its message with its formatting and goes on") {
        val player = ReadingPlayer()
        val action =
            PublishedResource(
                ChainRun.ACTION,
                RichMessageActionEntryDefinition.id.use(),
                RichMessageActionEntry(
                    Ref<PageElements.Element, SequencePage>(ResourceId("sequence")),
                    ChainRun.ACTION,
                    GraphPlacement(),
                    triggers = links(listOf("next")),
                    message = Var.Value(welcome),
                ),
            )
        ChainRun(action, listOf("next"), catalog, TriggeredRichMessageActionEntry_sendHandler(), ReadingPlayerProvider(player))
            .use { it.run() } shouldContainExactly listOf("next")

        player.read shouldContainExactly listOf(welcome)
    }

    test("showing a message from the panel sends the same rich text") {
        val player = ReadingPlayer()

        ShowRichMessage(Protagonist(PrincipalId(PrincipalId.MINECRAFT, "ann")), welcome).show(player)

        player.read shouldContainExactly listOf(welcome)
    }

    test("a new rich message starts empty") {
        val message = catalog.startingFields(TypeSelection.of(RichMessageActionEntryDefinition.id, emptyMap())).getValue("message")

        val plain = message.unwrapNamed() as DataValue.RecordWrapper
        plain.value.fields
            .single { it.name == "value" }
            .value
            .unwrapNamed() shouldBe DataValue.StringValueWrapper("")
    }

    test("the inspector previews the message a creator wrote and shows the same one to the chosen player") {
        val checked = (catalog.checked.resolve(RichMessageActionEntryDefinition.id.use()) as Resolution.Ready).value
        val shown =
            RichMessageActionEntryInspector_steps_Provider(DefaultPresentationRuntime())
                .build(
                    PresentationBuildBinding(
                        checked.presentationTemplate(),
                        PresentationRole.INSPECTOR,
                        nativeTypes = mapOf(Entry::class to EntryDefinition.id.namedTemplate()),
                    ),
                )
                .layout
                .allNodes()
                .mapNotNull { it.element }

        val preview = shown.filterIsInstance<PresentationElement.ComputedTextWrapper>().single().value
        val offered = shown.filterIsInstance<PresentationElement.ActionsWrapper>().single().value
        val emitted = (offered.items.single().action as EditorAction.EmitWrapper).value
        preview.capability shouldBe previewRichTextCapability.id
        emitted.event shouldBe ShowRichMessageDefinition.definition.id
        emitted.fields.single { it.name == "text" }.value shouldBe preview.payload
    }
}

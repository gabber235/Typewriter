package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.EntrySteps
import com.typewritermc.elements.entryInspector
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.minecraft.player.HasRichChat
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.engine.minecraft.text.previewRichTextCapability
import com.typewritermc.engine.minecraft.text.text
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.Triggered
import com.typewritermc.expression.literal
import com.typewritermc.extensions.basic.events.ShowRichMessageAction
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.EditorContext
import com.typewritermc.presentation.about
import com.typewritermc.presentation.boundPath
import com.typewritermc.presentation.emit
import com.typewritermc.presentation.invoke
import com.typewritermc.presentation.plainValue
import com.typewritermc.presentation.summary
import com.typewritermc.presentation.written
import com.typewritermc.stored.Changes
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/** Sends [message] to the player with its colours, clicks and hovers. */
@TypewriterType(id = "85cd2c73df434a6485c4022f9e9e7c27")
@TypewriterDisplay(
    name = "Rich Message Action",
    description = "Sends a chat message with colours, text the player can click or tips they can read on hover.",
    icon = "flowbite:message-dots-solid",
    color = Color.Hex.RED,
)
class RichMessageActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<Parameter> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    override val triggers: List<Link> = emptyList(),
    val message: Var<RichText, InteractionContext> = Var.Value(RichText("")),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry

@Rule
suspend fun Triggered<RichMessageActionEntry>.send(chat: HasRichChat) {
    chat.send(message())
    complete()
}

object RichMessageActionEntryInspector : Authoring {
    val about = RichMessageActionEntryDefinition.about { summary(message.input.written { it.text }) }

    /** What a creator starts from when adding a rich message. */
    val message = RichMessageActionEntryDefinition.rules { message { initialize { RichText("") } } }

    val steps =
        RichMessageActionEntryDefinition.entryInspector {
            EntrySteps.own {
                val text = message.input.plainValue()
                // Only a plain message has one look. What a formula gives can differ for each player.
                showIf({ text.isPlain }) { computedText(previewRichTextCapability, text.value) }
                message { label("Message") }
                showIf({ text.isPlain }) {
                    val player = context.read(EditorContext.targetProtagonist)
                    actions(message.input.boundPath()) {
                        action(
                            id = "show",
                            icon = "mdi:eye-outline",
                            label = literal("Show to player"),
                            action = emit(ShowRichMessageAction(protagonist = player, text = text.value)),
                        )
                    }
                }
            }
        }
}

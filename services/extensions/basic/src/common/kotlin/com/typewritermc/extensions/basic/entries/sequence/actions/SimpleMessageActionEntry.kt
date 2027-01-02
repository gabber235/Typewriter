package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.EntrySteps
import com.typewritermc.elements.entryInspector
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.HasChat
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.Triggered
import com.typewritermc.events.configuration
import com.typewritermc.expression.literal
import com.typewritermc.extensions.basic.events.ShowMessageAction
import com.typewritermc.extensions.basic.events.UsePlayerNameAction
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

@TypewriterType(id = "01a0b1fc-d60f-743f-aef8-5dce1c4ad200", revision = 1)
@TypewriterDisplay(
    name = "Simple Message Action",
    description = "Sends the player a chat message using your message style.",
    icon = "flowbite:message-dots-solid",
    color = Color.Hex.RED,
)
class SimpleMessageActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<Parameter> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    override val triggers: List<Link> = emptyList(),
    val message: Var<String, InteractionContext> = Var.Value(""),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry

/** Sends the entry's message to the protagonist the chain runs for, then continues the chain. */
@Rule
suspend fun Triggered<SimpleMessageActionEntry>.send(chat: HasChat) {
    val style = configuration(MessageAuthoring.style)
    val format = style.format()
    chat.send(format(style.prefix(), message()))
    complete()
}

object SimpleMessageActionEntryInspector : Authoring {
    val about = SimpleMessageActionEntryDefinition.about { summary(message.input.written { it }) }

    val steps =
        SimpleMessageActionEntryDefinition.entryInspector {
            EntrySteps.own {
                message { label("Message") }
                val text = message.input.plainValue()
                showIf({ text.isPlain }) {
                    val player = context.read(EditorContext.targetProtagonist)
                    actions(message.input.boundPath()) {
                        action(
                            id = "name",
                            icon = "mdi:account-outline",
                            label = literal("Use player name"),
                            action = emit(UsePlayerNameAction(protagonist = player, into = message.input.boundPath())),
                        )
                        action(
                            id = "show",
                            icon = "mdi:eye-outline",
                            label = literal("Show to player"),
                            action = emit(ShowMessageAction(protagonist = player, text = text.value)),
                        )
                    }
                }
            }
        }
}

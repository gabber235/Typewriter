package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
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
import com.typewritermc.expression.orElse
import com.typewritermc.extensions.basic.events.ShowMessageAction
import com.typewritermc.extensions.basic.events.UsePlayerNameAction
import com.typewritermc.formula.EntryInput
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.EditorContext
import com.typewritermc.presentation.PresentationInsets
import com.typewritermc.presentation.Spacing
import com.typewritermc.presentation.boundPath
import com.typewritermc.presentation.emit
import com.typewritermc.presentation.plainValue
import com.typewritermc.presentation.resourceHeading
import com.typewritermc.stored.Changes
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "01a0b1fc-d60f-743f-aef8-5dce1c4ad200", revision = 1)
@TypewriterDisplay(
    name = "Simple Message Action Entry",
    description = "This allows you to send a simple message to the player.",
    icon = "flowbite:message-dots-solid",
    color = Color.Hex.RED,
)
class SimpleMessageActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<EntryInput> = emptyList(),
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
    val simpleMessageActionEntryView =
        SimpleMessageActionEntryDefinition.presentation {
            resourceHeading(
                title = expressions.name.orElse(literal("Unnamed action")),
                color = literal(SimpleMessageActionEntryDefinition.display.color),
            )
            val text = message.input.plainValue()
            showIf({ text.isPlain }) {
                val player = context.read(EditorContext.targetProtagonist)
                val useName = emit(UsePlayerNameAction(protagonist = player, into = message.input.boundPath()))
                val show = emit(ShowMessageAction(protagonist = player, text = text.value))
                val gap = Spacing(8.0)
                padding(PresentationInsets(Spacing.NONE, gap, Spacing.NONE, gap)) {
                    wrap(spacing = gap, runSpacing = gap) {
                        button(label = literal("Use player name"), action = useName)
                        button(label = literal("Show to player"), action = show)
                    }
                }
            }
            remainingFields()
        }
}

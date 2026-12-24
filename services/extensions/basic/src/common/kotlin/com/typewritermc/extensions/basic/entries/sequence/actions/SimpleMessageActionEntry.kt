package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.events.Triggerable
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.events.HasChat
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.Triggered
import com.typewritermc.events.configuration
import com.typewritermc.expression.field
import com.typewritermc.expression.literal
import com.typewritermc.expression.orElse
import com.typewritermc.expression.shortcuts.isNotNull
import com.typewritermc.expression.withField
import com.typewritermc.extensions.basic.events.ShowMessageAction
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.EditorContext
import com.typewritermc.presentation.capture
import com.typewritermc.presentation.emit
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
    override val triggers: Set<Ref<SequenceTriggers.Entry, SequenceEntry>>,
    val message: Var<String, InteractionContext> = Var.Value(""),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
) : Triggerable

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
            // A computed message has no text yet to show or to write a name in.
            showIf({ message.field<String?>("value").isNotNull().orElse(literal(false)) }) {
                button(
                    label = literal("Use player name"),
                    action =
                        message.input.capture(
                            expressions.message.withField("value", context.read(EditorContext.targetName)),
                        ),
                )
                button(
                    label = literal("Show to player"),
                    action =
                        emit(
                            ShowMessageAction(
                                player = context.read(EditorContext.targetProtagonist),
                                text = expressions.message.field("value"),
                            ),
                        ),
                )
            }
            remainingFields()
        }
}

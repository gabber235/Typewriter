@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.elements

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.discovery.Authoring
import com.typewritermc.discovery.AuthoringType
import com.typewritermc.discovery.ViewBlock
import com.typewritermc.events.CalendarSubscriberDefinition
import com.typewritermc.events.DeadlineSubscriberDefinition
import com.typewritermc.events.VariableSubscriberDefinition
import com.typewritermc.expression.accent
import com.typewritermc.expression.eq
import com.typewritermc.expression.literal
import com.typewritermc.expression.not
import com.typewritermc.expression.orElse
import com.typewritermc.expression.shortcuts.trim
import com.typewritermc.formula.Var
import com.typewritermc.library.inspectorLayout
import com.typewritermc.presentation.Control
import com.typewritermc.presentation.Layout
import com.typewritermc.presentation.PlainChoice
import com.typewritermc.presentation.PresentationColor
import com.typewritermc.presentation.PresentedField
import com.typewritermc.presentation.Spacing
import com.typewritermc.presentation.asPresentationColor
import com.typewritermc.presentation.invoke
import com.typewritermc.presentation.plainValue
import com.typewritermc.presentation.presentationPart
import com.typewritermc.stored.Changes
import skirout.editor.v1.catalog.PresentationRole

/** The steps a creator reads in the inspector of an entry, from what comes in to what goes out. */
object EntrySteps {
    /** What has to be given to it. */
    val inputs = presentationPart<Entry>("entry.inputs")

    /** When it runs, or how long it counts. */
    val runs = presentationPart<Entry>("entry.runs")

    /** What it is about: the fields only this kind of entry has. The ones no step shows come after it. */
    val own = presentationPart<Entry>("entry.own")

    /** What it changes of what is saved. */
    val changes = presentationPart<Entry>("entry.changes")

    /** Where it goes on. */
    val next = presentationPart<Entry>("entry.next")

    /** Where it stands on its page. It comes last, because a creator drags the card instead. */
    val place = presentationPart<Entry>("entry.place")
}

/**
 * Says what differs in the inspector of this type and every type below it, as one of [EntrySteps]. All else comes from the
 * nearest type above that says it, so an entry only names the fields that need more than their own look.
 *
 * An entry with a `presentation` of its own instead starts from an empty inspector, without these steps and their tabs.
 *
 * ```kotlin
 * object ShopInspector : Authoring {
 *     val steps = ShopEntryDefinition.entryInspector { EntrySteps.own { price { label("Price") } } }
 * }
 * ```
 */
fun <P : Layout> AuthoringType<*, P>.entryInspector(body: P.() -> Unit): ViewBlock = parts(PresentationRole.INSPECTOR) { body() }

/** Says when an entry runs: always, never, or only when a formula says so. */
fun <C, S : Control> whenItRuns(condition: PresentedField<Var<Boolean, C>, S>) =
    condition {
        label("Runs")
        choicesOrFormula(formula = "Only when", PlainChoice("always", "Always", literal(true)), PlainChoice("never", "Never", literal(false)))
    }

/** Says what an entry changes, which is one short line for the many that change nothing. */
fun <C, S : Control> whatItChanges(changes: PresentedField<Var<Changes, C>, S>) =
    changes {
        label("Changes")
        choicesOrFormula(formula = "Something", PlainChoice("nothing", "Nothing"))
    }

/** Shows on the card of an entry that it does not always run, where the lines come in. */
context(_: CanvasCardScope, _: Layout)
fun <C> showWhenItRuns(
    condition: PresentedField<Var<Boolean, C>, *>,
    color: PresentationColor,
) = entering {
    val plain = condition.input.plainValue()
    showIf(plain.isPlain, whenFalse = { cardSign("mdi:filter-outline", "Runs only when its condition is true", color) }) {
        showIf((plain.value eq literal(false)).orElse(literal(false))) { cardSign("mdi:cancel", "Never runs", color) }
    }
}

/** Shows on the card of an entry that it changes something, where the lines go out. */
context(_: CanvasCardScope, _: Layout)
fun <C> showWhatItChanges(
    changes: PresentedField<Var<Changes, C>, *>,
    color: PresentationColor,
) = leaving {
    showIf(changes.input.plainValue().isPlain.not()) { cardSign("mdi:pencil-outline", "Changes something", color) }
}

/** The panel puts what a creator can set up for an entry here, beside the entry itself. */
internal const val CONFIGURATION = "resource.configuration"

/** The panel puts the links that lead to an entry here. */
internal const val INCOMING = "resource.incoming"

/** An entry needs no name of its own. One that is only ever used by name asks for it in its own rules. */
object EntryInspectorPresentation : Authoring {
    val entryView =
        EntryDefinition.presentation {
            tabs {
                tab("entry", literal("Entry")) {
                    steps(spacing = Spacing(14.0)) {
                        section {
                            name {
                                label("Name")
                                description(literal("Give this entry a name to use it in formulas."))
                                textInput { onComplete { value.trim() } }
                            }
                        }
                        section { EntrySteps.inputs() }
                        slot(INCOMING)
                        section { EntrySteps.runs() }
                        section {
                            EntrySteps.own()
                            remainingFields { exclude(page) }
                        }
                        section { EntrySteps.changes() }
                        section { EntrySteps.next() }
                        section { EntrySteps.place() }
                    }
                }
                tab("configuration", literal("Configuration")) {
                    inspectorLayout {
                        section { page { label("Page") } }
                        slot(CONFIGURATION)
                    }
                }
            }
        }

    val nothing =
        EntryDefinition.entryInspector {
            EntrySteps.place {}
            EntrySteps.inputs {}
            EntrySteps.runs {}
            EntrySteps.own {}
            EntrySteps.changes {}
            EntrySteps.next {}
        }
}

/** The entries the realm runs itself, which say the same things under a contract of their own. */
object SubscriberInspectors : Authoring {
    val variable =
        VariableSubscriberDefinition.entryInspector {
            EntrySteps.runs { whenItRuns(condition) }
            EntrySteps.changes { whatItChanges(changes) }
        }

    val variableCard =
        VariableSubscriberDefinition.canvasCard {
            showWhenItRuns(condition, appearance.accent.asPresentationColor())
            showWhatItChanges(changes, appearance.accent.asPresentationColor())
        }

    val deadlineCard =
        DeadlineSubscriberDefinition.canvasCard { showWhatItChanges(changes, appearance.accent.asPresentationColor()) }

    val calendarCard =
        CalendarSubscriberDefinition.canvasCard { showWhatItChanges(changes, appearance.accent.asPresentationColor()) }

    val deadline = DeadlineSubscriberDefinition.entryInspector { EntrySteps.changes { whatItChanges(changes) } }

    val calendar = CalendarSubscriberDefinition.entryInspector { EntrySteps.changes { whatItChanges(changes) } }
}

package com.typewritermc.extensions.conformance

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.HierarchyPath
import com.typewritermc.authoring.PlacementSdkProvider
import com.typewritermc.capability.RealmCapabilities
import com.typewritermc.capability.RealmCapability
import com.typewritermc.capability.RealmCommandContext
import com.typewritermc.capability.RealmCommandOutcome
import com.typewritermc.capability.RealmComputationContext
import com.typewritermc.capability.RealmSearch
import com.typewritermc.capability.RealmSearchContext
import com.typewritermc.capability.RealmSearchRequest
import com.typewritermc.capability.realmSearch
import com.typewritermc.discovery.Authoring
import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.discovery.TypewriterRegistrar
import com.typewritermc.elements.Element
import com.typewritermc.elements.Entry
import com.typewritermc.elements.EntrySteps
import com.typewritermc.elements.entryInspector
import com.typewritermc.expression.literal
import com.typewritermc.expression.orElse
import com.typewritermc.library.Book
import com.typewritermc.library.BookPages
import com.typewritermc.library.GraphPage
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.AppliedPresentation
import com.typewritermc.presentation.TextLines
import com.typewritermc.presentation.invoke
import com.typewritermc.presentation.resourceHeading
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import skirout.editor.v1.capability.NotificationSeverity
import skirout.editor.v1.capability.PanelInstruction
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.presentation.GraphDirection

/**
 * Polymorphic message family exercising generated schema discovery, serialized field aliases, and presentation
 * variant selection. The literal and repeated variants provide distinct concrete payloads for the conformance
 * entry and Realm capability fixtures.
 */
@Serializable
sealed interface SyntheticMessage

@TypewriterType(
    id = "019d1f6c1d2e72499fa386964e89721d",
)
data class LiteralMessage(
    val value: String,
) : SyntheticMessage

@TypewriterType(
    id = "019d1f6d0ac77d3e83304b0be26ed722",
)
data class RepeatedMessage(
    val value: String,
    @SerialName("repeat_count")
    val repetitions: Int,
) : SyntheticMessage

interface ConformanceEntry : Entry {
    override val page: Ref<PageElements.Element, SyntheticPage>
    override val placement: GraphPlacement
}

object ConformanceEntryInspector : Authoring {
    val steps = ConformanceEntryDefinition.entryInspector { EntrySteps.place { placement(using = PlacementSdkProvider) } }
}

/** Conformance fixture connecting generated element discovery to polymorphic authoring metadata. */
@TypewriterType(id = "019d1c2a8f7b7cc18c2a4a7b2fd1e281", revision = 1)
@TypewriterDisplay(
    name = "Synthetic Entry",
    description = "Verifies Typewriter discovery",
    icon = "material-symbols:science",
    color = Color.Hex.PURPLE,
)
data class SyntheticEntry(
    override val page: Ref<PageElements.Element, SyntheticPage>,
    override val name: String,
    override val placement: GraphPlacement,
    val message: SyntheticMessage,
    val cues: List<Ref<SyntheticEntryCues.Entry, SyntheticSegment>> = emptyList(),
) : ConformanceEntry

/** Concrete Page used by the reference and page catalog conformance checks. It lays out its elements as a graph. */
@TypewriterType(id = "019d3a87000170008000000000000001")
@TypewriterDisplay(name = "Synthetic", icon = "material-symbols:account-tree", color = "#7C4DFF")
data class SyntheticPage(
    override val book: Ref<BookPages.Page, Book>,
    override val name: String = "",
    override val chapter: HierarchyPath = HierarchyPath.Root,
    override val elements: List<Ref<PageElements.Page, Element>> = emptyList(),
) : GraphPage

object SyntheticPageEditor : Authoring {
    val syntheticPageView =
        SyntheticPageDefinition.presentation(roles = setOf(PresentationRole.WORKSPACE)) {
            elements { graph(GraphDirection.LEFT_TO_RIGHT) }
        }
}

/** Exposes search, computation, and command fixtures for generated Realm capability discovery. */
@RealmCapabilities
class SyntheticRealmCapabilities {
    /** Returns one matching repeated message and then completes the search stream. */
    @RealmCapability.Search
    context(_: RealmSearchContext)
    fun searchMessages(request: RealmSearchRequest<LiteralMessage>): RealmSearch<RepeatedMessage> =
        realmSearch {
            partial(listOf(RepeatedMessage(request.payload.value, 1)))
            complete()
        }

    /** Repeats the input value and returns the literal message result. */
    @RealmCapability.Computation
    context(_: RealmComputationContext)
    suspend fun repeatMessage(request: RepeatedMessage): LiteralMessage = LiteralMessage(request.value.repeat(request.repetitions))

    /** Emits a successful panel notification containing the input value. */
    @RealmCapability.Command
    context(_: RealmCommandContext)
    suspend fun publishMessage(request: LiteralMessage): RealmCommandOutcome =
        RealmCommandOutcome(
            instructions =
                listOf(
                    PanelInstruction.createNotify(
                        severity = NotificationSeverity.SUCCESS,
                        message = request.value,
                    ),
                ),
        )
}

object LiteralMessageEditorPresentation : Authoring {
    val literalMessageView =
        LiteralMessageDefinition.presentation(priority = 100) {
            value { textInput { lines(TextLines.Multiple()) } }
        }
}

object RepeatedMessageEditorPresentation : Authoring {
    val repeatedMessageView =
        RepeatedMessageDefinition.presentation(priority = 100) {
            value { textInput() }
            repetitions { numericInput() }
        }
}

object LiteralMessageCompactPresentation : Authoring {
    val literalMessageView =
        LiteralMessageDefinition.presentation(priority = 10) {
            value { textInput() }
        }
}

object RepeatedMessageCompactPresentation : Authoring {
    val repeatedMessageView =
        RepeatedMessageDefinition.presentation(priority = 10) {
            value { textInput() }
        }
}

object SyntheticEntryEditorPresentation : Authoring {
    val syntheticEntryView =
        SyntheticEntryDefinition.presentation(priority = 100) {
            resourceHeading(
                title = expressions.name.orElse(literal("Unnamed entry")),
                color = literal(SyntheticEntryDefinition.display.color),
            )
            message {
                label("Message")
                polymorphicInput {
                    form(
                        AppliedPresentation(LiteralMessageDefinition.use, LiteralMessageEditorPresentation.literalMessageView),
                        literal("Literal"),
                    )
                    form(
                        AppliedPresentation(RepeatedMessageDefinition.use, RepeatedMessageEditorPresentation.repeatedMessageView),
                        literal("Repeated"),
                    )
                }
            }
            remainingFields()
        }
}

object SyntheticEntryCompactPresentation : Authoring {
    val syntheticEntryView =
        SyntheticEntryDefinition.presentation(priority = 10) {
            resourceHeading(
                title = expressions.name.orElse(literal("Unnamed entry")),
                color = literal(SyntheticEntryDefinition.display.color),
            )
            message {
                polymorphicInput {
                    form(
                        AppliedPresentation(LiteralMessageDefinition.use, LiteralMessageCompactPresentation.literalMessageView),
                        literal("Literal"),
                    )
                    form(
                        AppliedPresentation(RepeatedMessageDefinition.use, RepeatedMessageCompactPresentation.repeatedMessageView),
                        literal("Repeated"),
                    )
                }
            }
            remainingFields()
        }
}

/** Registers the conformance runtime scope and owns no external resources. */
@TypewriterRegistrar(id = "synthetic")
class SyntheticRuntimeRegistrar : RuntimeRegistrar {
    context(scope: RuntimeScope)
    override suspend fun register() {
        scope.own {}
    }
}

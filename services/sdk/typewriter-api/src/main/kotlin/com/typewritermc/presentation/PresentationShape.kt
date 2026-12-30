package com.typewritermc.presentation

import com.typewritermc.dsl.TypewriterDsl
import skirout.editor.v1.presentation.PresentationContainerShape
import skirout.editor.v1.presentation.PresentationEdgeBite
import skirout.editor.v1.presentation.PresentationEdgeRepeat
import skirout.editor.v1.presentation.PresentationEdgeRun
import skirout.editor.v1.presentation.PresentationEdgeShare
import skirout.editor.v1.presentation.PresentationEdgeStep
import kotlin.reflect.KClass
import skirout.editor.v1.presentation.PresentationEdge as WireEdge
import skirout.editor.v1.presentation.PresentationEdgeLength as WireLength
import skirout.editor.v1.presentation.PresentationShape as WireShape

/** Where a container gets its outline: a [PresentationShape] of its own, the one a [PresentationShapeKey] names, or a drawn one. */
sealed interface PresentationShapeSource

/** A sheet of paper. */
data object PaperSheet : PresentationShapeSource

/** Color laid on paper with a wide brush. */
data object ColorWash : PresentationShapeSource

/** The outline of a container, whose content and shadows follow it. An edge that is null is straight. */
data class PresentationShape(
    val top: PresentationEdge? = null,
    val bottom: PresentationEdge? = null,
) : PresentationShapeSource

/** One edge of a container, made with [edge]. */
class PresentationEdge internal constructor(
    internal val steps: List<PresentationEdgeStep>,
)

/** How much of an edge a step takes. Fixed lengths that do not fit all shrink alike, so a shape holds at any size. */
sealed interface PresentationEdgeLength {
    data class Pixels(
        val pixels: Double,
    ) : PresentationEdgeLength {
        init {
            require(pixels.isFinite() && pixels > 0.0) { "An edge length must be finite and positive." }
        }
    }

    /** [of] the whole edge, and never more than [atMost] pixels. */
    data class Share(
        val of: Double,
        val atMost: Double? = null,
    ) : PresentationEdgeLength {
        init {
            require(of > 0.0 && of <= 1.0) { "A share of an edge must be above zero and at most one." }
            require(atMost == null || (atMost.isFinite() && atMost > 0.0)) { "The most a share takes must be finite and positive." }
        }
    }

    /** What the other steps leave over, divided by [weight]. */
    data class Rest(
        val weight: Double = 1.0,
    ) : PresentationEdgeLength {
        init {
            require(weight.isFinite() && weight > 0.0) { "The weight of a rest must be finite and positive." }
        }
    }
}

/**
 * Draws an edge from its start to its end. Depths are pixels into the container, so an edge never takes room outside
 * it, and an edge turns around with the reading direction:
 *
 * ```kotlin
 * val ticket = edge { straight(43.0); bite(radius = 7.0); straight() }
 * val tab = edge { straight(Share(0.42, atMost = 96.0)); curve(depth = 7.0, length = 16.0); straight() }
 * ```
 */
fun edge(configure: PresentationEdgeScope.() -> Unit): PresentationEdge {
    val scope = PresentationEdgeScope().apply(configure)
    require(scope.steps.isNotEmpty()) { "An edge needs at least one step. Leave it out for a straight one." }
    return PresentationEdge(scope.steps.toList())
}

@TypewriterDsl
class PresentationEdgeScope internal constructor(
    private var depth: Double = 0.0,
) {
    internal val steps = mutableListOf<PresentationEdgeStep>()

    /** Goes on at the depth it is at. */
    fun straight(length: PresentationEdgeLength = PresentationEdgeLength.Rest()) = run(depth, length, smooth = false)

    fun straight(length: Double) = straight(PresentationEdgeLength.Pixels(length))

    /** Goes to [depth] in a straight line. */
    fun slant(
        depth: Double,
        length: PresentationEdgeLength = PresentationEdgeLength.Rest(),
    ) = run(depth, length, smooth = false)

    fun slant(
        depth: Double,
        length: Double,
    ) = slant(depth, PresentationEdgeLength.Pixels(length))

    /** Goes to [depth] in a flowing line, without a corner. */
    fun curve(
        depth: Double,
        length: PresentationEdgeLength = PresentationEdgeLength.Rest(),
    ) = run(depth, length, smooth = true)

    fun curve(
        depth: Double,
        length: Double,
    ) = curve(depth, PresentationEdgeLength.Pixels(length))

    /** Takes half a circle out of the container. */
    fun bite(radius: Double) {
        require(radius.isFinite() && radius > 0.0) { "The radius of a bite must be finite and positive." }
        steps += PresentationEdgeStep.BiteWrapper(PresentationEdgeBite(radius = radius))
    }

    /** As many whole copies of [body] as fit, each about [every] pixels long. A copy ends at the depth it began at. */
    fun repeat(
        every: Double,
        body: PresentationEdgeScope.() -> Unit,
    ) {
        require(every.isFinite() && every > 0.0) { "The length of a repeated piece must be finite and positive." }
        val piece = PresentationEdgeScope(depth).apply(body)
        require(piece.steps.isNotEmpty()) { "A repeated piece needs at least one step." }
        require(piece.depth == depth) { "A repeated piece must end at the depth it began at, $depth, but ends at ${piece.depth}." }
        steps += PresentationEdgeStep.RepeatWrapper(PresentationEdgeRepeat(every = every, steps = piece.steps.toList()))
    }

    private fun run(
        depth: Double,
        length: PresentationEdgeLength,
        smooth: Boolean,
    ) {
        require(depth.isFinite() && depth >= 0.0) { "The depth of an edge must be finite and nonnegative." }
        steps += PresentationEdgeStep.RunWrapper(PresentationEdgeRun(length = length.wire(), depth = depth, smooth = smooth))
        this.depth = depth
    }
}

/**
 * A shape that types inherit from each other, identified like a [PresentationPartKey]. A container asks for it as its
 * shape; the nearest type that gives one decides.
 */
class PresentationShapeKey<Owner : Any>
    @PublishedApi
    internal constructor(
        val ownerClass: KClass<Owner>,
        val name: String,
    ) : PresentationShapeSource

inline fun <reified Owner : Any> presentationShape(name: String): PresentationShapeKey<Owner> {
    require(name.isNotBlank()) { "Presentation shape names must not be blank." }
    return PresentationShapeKey(Owner::class, name)
}

/** Gives this shape for the type presented here and every type below it that says nothing else. */
context(layout: Layout)
operator fun PresentationShapeKey<*>.invoke(shape: PresentationShape) = layout.shape(this, shape)

private fun PresentationEdgeLength.wire(): WireLength =
    when (this) {
        is PresentationEdgeLength.Pixels -> WireLength.PixelsWrapper(pixels)
        is PresentationEdgeLength.Share -> WireLength.ShareWrapper(PresentationEdgeShare(of = of, atMost = atMost))
        is PresentationEdgeLength.Rest -> WireLength.RestWrapper(weight)
    }

internal fun PresentationShape.wire(): WireShape = WireShape(top = top?.wire(), bottom = bottom?.wire())

private fun PresentationEdge.wire(): WireEdge = WireEdge(steps = steps)

internal fun PresentationShapeSource?.wire(state: PresentationBuildState): PresentationContainerShape =
    when (this) {
        null -> PresentationContainerShape.ROUNDED
        PaperSheet -> PresentationContainerShape.SHEET
        ColorWash -> PresentationContainerShape.WASH
        is PresentationShape -> PresentationContainerShape.OwnWrapper(wire())
        is PresentationShapeKey<*> -> PresentationContainerShape.PartWrapper(state.partId(ownerClass, name))
    }

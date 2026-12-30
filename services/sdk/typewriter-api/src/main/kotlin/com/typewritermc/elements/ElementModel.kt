package com.typewritermc.elements

import com.typewritermc.authoring.AuthoringOnly
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.Placement
import com.typewritermc.authoring.TimelineCuePlacement
import com.typewritermc.authoring.TimelineKeyframePlacement
import com.typewritermc.authoring.TimelineSegmentPlacement
import com.typewritermc.library.GraphPage
import com.typewritermc.library.Page
import com.typewritermc.library.PageElements
import com.typewritermc.types.Ref
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterRecordContract

/** Base contract for authored instances that can be referenced by other content. */
@TypewriterRecordContract
interface Element : Resource {
    val page: Ref<PageElements.Element, Page>
    val name: String
    val placement: Placement
}

/** An element that can occupy an entry role. */
interface Entry : Element

/**
 * An element that says something to the people who author a page and does nothing in the game.
 *
 * It can stand on every [GraphPage], of this extension or another. Declare its look with an item presentation, and with
 * an item editor when it is written in its place. An annotation that carries what lies on it is a
 * [com.typewritermc.authoring.Carrier] too.
 */
@TypewriterRecordContract
interface Annotation :
    Element,
    AuthoringOnly {
    override val page: Ref<PageElements.Element, GraphPage>
    override val placement: GraphPlacement
}

/** An authored timeline cue. */
@TypewriterRecordContract
interface Cue : Resource {
    val placement: TimelineCuePlacement
}

/** A cue spanning a frame interval. */
interface Segment : Cue {
    override val placement: TimelineSegmentPlacement
}

/** A cue placed at one frame. */
interface Keyframe : Cue {
    override val placement: TimelineKeyframePlacement
}

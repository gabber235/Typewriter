package com.typewritermc.testing.example

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.TimelineKeyframePlacement
import com.typewritermc.authoring.TimelineSegmentPlacement
import com.typewritermc.extensions.conformance.LiteralMessage
import com.typewritermc.extensions.conformance.RepeatedMessage
import com.typewritermc.extensions.conformance.bakeryEntry
import com.typewritermc.extensions.conformance.boatRentalEntry
import com.typewritermc.extensions.conformance.fishStallEntry
import com.typewritermc.extensions.conformance.message
import com.typewritermc.extensions.conformance.name
import com.typewritermc.extensions.conformance.price
import com.typewritermc.extensions.conformance.signPostEntry
import com.typewritermc.extensions.conformance.stallEntry
import com.typewritermc.extensions.conformance.syntheticEntry
import com.typewritermc.extensions.conformance.syntheticKeyframe
import com.typewritermc.extensions.conformance.syntheticPage
import com.typewritermc.extensions.conformance.syntheticPageReferenceEntry
import com.typewritermc.extensions.conformance.syntheticRemark
import com.typewritermc.extensions.conformance.syntheticSegment
import com.typewritermc.extensions.conformance.syntheticStage
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.setup.Setup
import com.typewritermc.setup.setup

/** One of every type the conformance extension adds: what no shipped extension has yet, such as cues with keyframes. */
val conformanceContent: Setup<*> =
    setup("conformance") {
        library {
            books.book("conformance") {
                title("Conformance")
                pages.syntheticPage("page") {
                    name("Everything the extension adds")
                    val page = handle
                    elements.syntheticEntry("literal") {
                        placement = GraphPlacement(x = 0, y = 0, width = 4)
                        name("says_it_once")
                        message(LiteralMessage("Once is enough."))
                        cues.syntheticSegment("cue") {
                            placement = TimelineSegmentPlacement(startFrame = 0, endFrame = 40)
                            keyframes.syntheticKeyframe("start") { placement = TimelineKeyframePlacement(frame = 5) }
                            keyframes.syntheticKeyframe("end") { placement = TimelineKeyframePlacement(frame = 30) }
                        }
                    }
                    elements.syntheticEntry("repeated") {
                        placement = GraphPlacement(x = 5, y = 0, width = 4)
                        name("says_it_three_times")
                        message(RepeatedMessage("Again!", 3))
                    }
                    elements.syntheticPageReferenceEntry("reference") {
                        placement = GraphPlacement(x = 0, y = 3, width = 4)
                        name("points_at_a_page")
                        referencedPage = page
                    }
                    elements.syntheticStage("stage") {
                        placement = GraphPlacement(x = 5, y = 2, width = 6, height = 4)
                        name("holds_what_lies_on_it")
                    }
                    elements.syntheticRemark("remark") {
                        placement = GraphPlacement(x = 0, y = 5, width = 4)
                        name("Only for who writes")
                    }
                    elements.stallEntry("stall") {
                        placement = GraphPlacement(x = 0, y = 7, width = 5)
                        name("Fruit of the season")
                    }
                    elements.bakeryEntry("bakery") {
                        placement = GraphPlacement(x = 6, y = 7, width = 5)
                        name("Bread at the quay")
                        price(4)
                    }
                    elements.signPostEntry("sign") {
                        placement = GraphPlacement(x = 6, y = 9, width = 5)
                        name("To the lighthouse")
                    }
                    elements.boatRentalEntry("boats") {
                        placement = GraphPlacement(x = 0, y = 11, width = 5)
                        name("Boats by the hour")
                    }
                    elements.fishStallEntry("fish") {
                        placement = GraphPlacement(x = 0, y = 9, width = 5)
                        name("Fish of the day")
                    }
                }
            }
        }
    }

package com.typewritermc.authoring

import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterRecordContract

/**
 * A resource on a [GraphLayout] that carries whatever lies on it, such as a tinted area behind cards.
 *
 * Another member lies on it while its middle is inside its [GraphPlacement], and belongs to the smallest carrier that
 * holds it. Nothing about that is stored. An editor draws carriers behind the other members, moves what lies on one
 * along with it in one change, and lets members be placed on it.
 */
@TypewriterRecordContract
interface Carrier : Resource

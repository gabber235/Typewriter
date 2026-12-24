package com.typewritermc.live

import com.typewritermc.types.Acyclic
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterRelationFamily

/**
 * A resource whose formulas decide the live values about it, as the criterion of an audience decides who is in it, and
 * as an entry whose formula is watched decides what it gives now. A formula of it that needs one of those values, also
 * through other resources, has no answer and is refused at publish. The answers are kept rather than asked for each
 * event, so one that rolls keeps its roll, and the creator is warned.
 */
@TypewriterRecordContract
interface DecidesLive : Resource

/** The live values about the second endpoint need those about the first, as being in an audience takes being in its parent. */
@TypewriterRelationFamily(LIVE_NEEDS_RELATION_FAMILY_ID)
interface LiveNeeds : Acyclic

const val LIVE_NEEDS_RELATION_FAMILY_ID = "live.needs"

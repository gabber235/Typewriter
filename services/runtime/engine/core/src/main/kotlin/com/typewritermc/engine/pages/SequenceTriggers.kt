package com.typewritermc.engine.pages

import com.typewritermc.engine.events.Triggerable
import com.typewritermc.types.DeletionPolicy
import com.typewritermc.types.Many
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.RelationDeletePolicy

/**
 * Declares the directed links between authored entries and the entries they trigger next. A link is a record of its own,
 * [com.typewritermc.engine.events.Link], so it goes as a whole when the entry it leads to is deleted.
 *
 * The generated relation supplies typed references for entry fields; it does not execute the sequence.
 */
@ReferenceContract(SEQUENCE_TRIGGERS_RELATION_ID)
interface SequenceTriggersContract {
    interface Entry : Many<ChainEntry>

    @DeletionPolicy(RelationDeletePolicy.REMOVE_ITEM)
    interface Trigger : Many<Triggerable>
}

const val SEQUENCE_TRIGGERS_RELATION_ID = "01a0b1fcd60f743faef85dce1c4ad201"

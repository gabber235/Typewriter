package com.typewritermc.engine.overrides

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.audiences.AudienceChild
import com.typewritermc.engine.pages.ManifestPage
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Prioritized
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.live.DecidesLive
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterTypeImports

/**
 * An entry that makes a player see something with fields of its own, such as a tab list, while [during] holds and its book
 * applies to them. Under an audience it only counts for who is inside. Of one kind a player sees the one with the highest
 * priority, which an engine gives as [com.typewritermc.live.Shown].
 */
@TypewriterRecordContract
interface ShownEntry :
    AudienceChild,
    Prioritized,
    DecidesLive {
    override val page: Ref<PageElements.Element, ManifestPage>
    override val placement: GraphPlacement
    val during: Var<Boolean, InteractionContext>
}

/** Gives [ShownEntry] its catalog type, since only extensions have entries of it. */
@TypewriterTypeImports(ShownEntry::class)
internal object ShownTypeImports

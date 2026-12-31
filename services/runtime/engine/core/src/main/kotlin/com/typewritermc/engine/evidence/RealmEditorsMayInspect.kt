package com.typewritermc.engine.evidence

import com.typewritermc.evidence.InspectionAccess
import com.typewritermc.evidence.InspectionRequest

/**
 * Who may edit the realm may see what happens to its players.
 *
 * Nothing tells opening a realm from editing it yet: the broker lets the members of its organization do both. It lets
 * only them send this request, and the engine that asks here has just found the tab of the viewer open, so there is
 * nothing left to refuse. A design of permissions replaces this.
 */
object RealmEditorsMayInspect : InspectionAccess {
    override suspend fun permits(request: InspectionRequest): Boolean = true
}

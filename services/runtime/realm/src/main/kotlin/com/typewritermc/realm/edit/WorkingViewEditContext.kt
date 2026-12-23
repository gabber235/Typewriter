package com.typewritermc.realm.edit

import com.typewritermc.authoring.edit.AuthoringPlanningSession
import com.typewritermc.authoring.edit.Preview
import com.typewritermc.authoring.edit.WorkingEditContext
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.CapturedAuthoringReads
import com.typewritermc.realm.authoring.GraphOperation

/** An edit prepared on a view of the realm's own store, which reads what the realm's graph answers about it. */
internal class WorkingViewEditContext private constructor(
    baseline: AuthoringView,
    invocationId: String,
    session: AuthoringPlanningSession<AuthoringView>,
) : WorkingEditContext<AuthoringView, CapturedAuthoringReads>(
        baseline,
        invocationId,
        session,
        CapturedAuthoringReads(baseline, reading = { session.view }),
    ) {
    constructor(
        baseline: AuthoringView,
        invocationId: String,
    ) : this(baseline, invocationId, planningSession(baseline, invocationId))
}

/** Plans an edit on [baseline], judged at the end as the realm judges a save. */
internal fun planningSession(
    baseline: AuthoringView,
    invocationId: String,
): AuthoringPlanningSession<AuthoringView> =
    AuthoringPlanningSession(baseline, invocationId) { edit ->
        when (val proposed = baseline.propose(edit, GraphOperation.PREVIEW_JUDGE)) {
            is Proposal.Refused -> Preview.Refused(proposed.problems)
            is Proposal.Accepted -> proposed.view.catalog.use { Preview.Accepted(proposed.plan) }
        }
    }

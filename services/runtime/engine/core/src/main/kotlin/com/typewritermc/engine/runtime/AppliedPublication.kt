package com.typewritermc.engine.runtime

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import skirout.editor.v1.type_catalog.PublicationId

/**
 * The publication this engine deployment runs, for its host: an engine part such as a host's bridge asks for it and
 * reports it on. [publication] is null before the first and changes once the event runtime runs the next, so an
 * observer that starts late hears the current one at once.
 */
class AppliedPublication {
    private val now = MutableStateFlow<PublicationId?>(null)

    /** The publication the event runtime runs now, null before the first. */
    val publication: StateFlow<PublicationId?> = now.asStateFlow()

    internal fun applied(publication: PublicationId) {
        now.value = publication
    }
}

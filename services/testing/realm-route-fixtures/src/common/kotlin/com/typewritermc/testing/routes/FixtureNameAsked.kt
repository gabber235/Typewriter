package com.typewritermc.testing.routes

import com.typewritermc.authoring.BoundPath
import com.typewritermc.events.Event
import com.typewritermc.types.TypewriterType

/** Asks a server for a name to save in [into]. */
@TypewriterType(id = "a0000000000000000000000000000f2a")
data class FixtureNameAsked(
    @kotlinx.serialization.Contextual val into: BoundPath<String>,
) : Event

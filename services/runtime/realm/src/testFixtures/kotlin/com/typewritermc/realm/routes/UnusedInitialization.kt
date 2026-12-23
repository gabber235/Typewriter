package com.typewritermc.realm.routes

import com.typewritermc.authoring.InitializationRuntime
import skirout.editor.v1.catalog.PreparationOperation
import skirout.editor.v1.catalog.PrepareValueResult

/** An initialization runtime for a Realm whose catalog routes never prepare a value; any call fails the test. */
internal data object UnusedInitialization : InitializationRuntime {
    override suspend fun step(operation: PreparationOperation): PrepareValueResult = error("Not used")
}

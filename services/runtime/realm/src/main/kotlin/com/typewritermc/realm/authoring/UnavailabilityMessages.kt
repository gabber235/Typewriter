package com.typewritermc.realm.authoring

import com.typewritermc.types.catalog.DerivedFailure
import com.typewritermc.types.catalog.Unavailability
import com.typewritermc.types.catalog.contentOwner
import skirout.editor.v1.type_catalog.TypeDefinitionId

/** What a creator reads about a use of [type], which is unavailable for this reason. */
internal fun Unavailability.message(type: TypeDefinitionId): String =
    when (this) {
        Unavailability.Missing -> "A custom type used here no longer exists."
        Unavailability.AliasLoop -> "The custom type used here is defined by itself."
        is Unavailability.Invalid -> "The custom type used here is not valid ($code)."
        is Unavailability.Computed -> if (at.owner == type.contentOwner()) at.failure.message() else at.failure.aliasedMessage()
    }

/** What a creator reads about a computed type that leads nowhere; a failed bind gives its own words. */
private fun DerivedFailure.message(): String =
    when (this) {
        DerivedFailure.NoBlock -> "No bind computes the type used here."
        is DerivedFailure.Conflict -> "More than one bind computes the type used here, so none decides it."
        is DerivedFailure.Loop -> "The type used here is computed from itself."
        is DerivedFailure.Failed -> "The type used here could not be computed: $message"
    }

/** What a creator reads about a computed type that follows another resource's computed type, which leads nowhere. */
private fun DerivedFailure.aliasedMessage(): String =
    "The type used here follows another resource's computed type, which " +
        when (this) {
            DerivedFailure.NoBlock -> "no bind computes."
            is DerivedFailure.Conflict -> "more than one bind computes, so none decides it."
            is DerivedFailure.Loop -> "is computed from itself."
            is DerivedFailure.Failed -> "could not be computed: $message"
        }

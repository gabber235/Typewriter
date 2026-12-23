package com.typewritermc.authoring.edit

import com.typewritermc.services.libs.utils.sha256Hex
import skirout.editor.v1.authoring.CommitPreparedEditRequest
import skirout.editor.v1.authoring.UndoAuthoringCommitRequest

/*
 * What names a whole request in the realm's receipts. A resend has the digest of the first send, and any other request
 * has another one, so evidence of one save never stands for a different save that used its key.
 */

fun CommitPreparedEditRequest.digest(): String =
    CommitPreparedEditRequest.serializer
        .toBytes(this)
        .toByteArray()
        .sha256Hex()

fun UndoAuthoringCommitRequest.digest(): String =
    UndoAuthoringCommitRequest.serializer
        .toBytes(this)
        .toByteArray()
        .sha256Hex()

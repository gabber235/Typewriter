package com.typewritermc.realm.edit

import com.typewritermc.authoring.edit.conflicts
import com.typewritermc.authoring.of
import skirout.editor.v1.authoring.AuthoringCommit
import skirout.editor.v1.authoring.AuthoringCommitId
import skirout.editor.v1.authoring.UndoConflict
import skirout.editor.v1.authoring.UndoObstacle
import skirout.editor.v1.type_catalog.ValueLocation

/** The commits of this list, newest first, that no later one of it undoes. */
private fun List<AuthoringCommit>.standing(): List<AuthoringCommit> {
    val undone = hashSetOf<AuthoringCommitId>()
    return filter { commit ->
        val stands = commit.id !in undone
        if (stands) commit.undoes?.let(undone::add)
        stands
    }
}

/**
 * The commit among those [later] than this one, newest first, that undid it and was not undone itself. It is asked before
 * [obstacles], since a commit that changed nothing has no value an obstacle could name.
 */
internal fun AuthoringCommit.undoneBy(later: List<AuthoringCommit>): AuthoringCommitId? =
    later.standing().firstOrNull { it.undoes == id }?.id

/**
 * What the commits [later] than this one, newest first, put in the way of undoing it: each that touched what the undo
 * relies on, even when the value is the same again. A commit undone since counts for nothing, and neither does its undo,
 * except for what that undo wrote besides.
 */
internal fun AuthoringCommit.obstacles(later: List<AuthoringCommit>): List<UndoConflict> {
    val relied = changes.flatMap { it.reliedOn() }.distinct()
    val byId = later.associateBy { it.id }
    return later.standing().flatMap { commit ->
        val reversed = commit.undoes?.let(byId::get)
        val restored = reversed?.changes?.flatMap { it.touched() }.orEmpty()
        val wrote = commit.changes.flatMap { it.touched() }.filterNot { touch -> restored.any { it overlaps touch } }
        relied.filter { own -> wrote.any { it overlaps own } }.map {
            UndoConflict(at = it.location, obstacle = UndoObstacle.ChangedByWrapper(commit.id))
        }
    }
}

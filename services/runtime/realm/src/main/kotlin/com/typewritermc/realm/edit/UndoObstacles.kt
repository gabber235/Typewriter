package com.typewritermc.realm.edit

import com.typewritermc.authoring.edit.conflicts
import com.typewritermc.authoring.of
import skirout.editor.v1.authoring.AuthoringCommit
import skirout.editor.v1.authoring.AuthoringCommitId
import skirout.editor.v1.authoring.UndoConflict
import skirout.editor.v1.authoring.UndoObstacle
import skirout.editor.v1.type_catalog.ValueLocation

/**
 * What the commits [later] than this one, newest first, put in the way of undoing it: its own undo, or a commit that
 * touched what the undo relies on, even when the value is the same again. A commit undone since counts for nothing, and
 * neither does its undo, except for what that undo wrote besides.
 */
internal fun AuthoringCommit.obstacles(later: List<AuthoringCommit>): List<UndoConflict> {
    val relied = changes.flatMap { it.reliedOn() }.distinct()
    val byId = later.associateBy { it.id }
    val undone = hashSetOf<AuthoringCommitId>()
    val conflicts = mutableListOf<UndoConflict>()
    later.forEach { commit ->
        if (commit.id in undone) return@forEach
        val target = commit.undoes
        if (target == id) {
            val at = changes.firstOrNull()?.at ?: return listOf()
            return listOf(UndoConflict(at = at, obstacle = UndoObstacle.UndoneByWrapper(commit.id)))
        }
        val reversed = target?.let(byId::get)
        if (reversed != null) undone += reversed.id
        val restored = reversed?.changes?.flatMap { it.touched() }.orEmpty()
        val wrote = commit.changes.flatMap { it.touched() }.filterNot { touch -> restored.any { it overlaps touch } }
        relied.filter { own -> wrote.any { it overlaps own } }.mapTo(conflicts) {
            UndoConflict(at = it.location, obstacle = UndoObstacle.ChangedByWrapper(commit.id))
        }
    }
    return conflicts
}

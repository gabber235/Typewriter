package com.typewritermc.realm.routes

import skirout.editor.v1.authoring.AuthoringChanged
import skirout.editor.v1.authoring.AuthoringCommit
import skirout.editor.v1.authoring.ChangedCommit
import skirout.editor.v1.type_catalog.CatalogGeneration

/**
 * The commits the next hint tells about. It holds at most [MOST_COMMITS] commits and [MOST_RESOURCES] resources, however
 * long no hint can be sent, and remembers that it left something out.
 */
internal class PendingHint {
    private val commits = mutableListOf<ChangedCommit>()
    private var resources = 0
    private var more = false

    fun add(commit: AuthoringCommit) {
        synchronized(this) {
            if (commits.size == MOST_COMMITS) {
                more = true
                return
            }
            val written = commit.changes.mapTo(linkedSetOf()) { it.at.resource }
            val told = written.take(MOST_RESOURCES - resources)
            commits += ChangedCommit(commit = commit.id, actor = commit.actor, resources = told)
            resources += told.size
            if (told.size < written.size) more = true
        }
    }

    /** Hands over what is pending as a hint for [generation]. */
    fun take(generation: CatalogGeneration): AuthoringChanged =
        synchronized(this) {
            AuthoringChanged(generation = generation, commits = commits.toList(), more = more).also {
                commits.clear()
                resources = 0
                more = false
            }
        }

    /** A hint that was taken may not have arrived, so the next one says that something is missing. */
    fun lost() = synchronized(this) { more = true }

    private companion object {
        const val MOST_COMMITS = 16
        const val MOST_RESOURCES = 64
    }
}

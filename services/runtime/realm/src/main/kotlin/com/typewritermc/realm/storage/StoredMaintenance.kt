package com.typewritermc.realm.storage

import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

/** A bounded turn of maintenance. The host owns the coroutine workers and supplies the active rule registry. */
internal class StoredMaintenance(
    private val repository: StoredRepository,
    private val bindings: suspend (scan: String?, owners: List<String>) -> List<StoredDependent>,
    private val evaluate: suspend (key: String, view: StoredView) -> Unit,
    private val pageSize: Int = 128,
) {
    init {
        require(pageSize > 0)
    }

    suspend fun step(): Boolean {
        currentCoroutineContext().ensureActive()
        var progressed = false
        repository.invalidations(1).firstOrNull()?.let { event ->
            val page = repository.dependencyPage(event, pageSize)
            val seeds =
                if (event.cursor == null &&
                    event.population.isNotEmpty()
                ) {
                    bindings(null, event.population.toList())
                } else {
                    emptyList()
                }
            progressed = repository.advanceInvalidation(event, page, seeds) || progressed
        }
        // Every turn reserves scan progress even while demanded work keeps arriving.
        repository.scans(1).firstOrNull()?.let { scan ->
            val population = repository.population(scan.cursor, pageSize)
            val seeds = bindings(scan.key, population)
            progressed =
                repository.advanceScan(scan, population.lastOrNull() ?: scan.cursor, seeds, population.size < pageSize) || progressed
        }
        val selected = (repository.work(pageSize) + repository.work(1, foreground = false)).distinctBy { it.key }
        for (work in selected) {
            currentCoroutineContext().ensureActive()
            if (!repository.attempt(work)) continue
            val view = repository.view(checkNotNull(repository.publication()) { "No active stored publication" }, work.owners)
            evaluate(work.key, view)
            repository.complete(work, view.result())
            progressed = true
        }
        return progressed
    }
}

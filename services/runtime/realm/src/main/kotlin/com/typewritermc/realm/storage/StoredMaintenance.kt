package com.typewritermc.realm.storage

import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal data class StoredSeedPage(
    val bindings: List<StoredDependent>,
    val cursor: String?,
    val finished: Boolean,
)

/** A bounded turn of maintenance. The host owns the coroutine workers and supplies the active rule registry. */
internal class StoredMaintenance(
    private val repository: StoredRepository,
    private val bindings: suspend (scan: String?, owners: List<String>) -> List<StoredDependent>,
    private val evaluate: suspend (work: StoredWork, view: StoredView) -> Unit,
    private val pageSize: Int = 128,
    private val changed: suspend (StoredInvalidation) -> List<StoredDependent> = { emptyList() },
    private val enumerate: (suspend (StoredScan, Int) -> StoredSeedPage)? = null,
) {
    init {
        require(pageSize > 0)
    }

    suspend fun step(): Boolean {
        currentCoroutineContext().ensureActive()
        var progressed = false
        repository.invalidations(1).firstOrNull()?.let { event ->
            val page = repository.dependencyPage(event, pageSize)
            val populationSeeds =
                if (event.cursor == null &&
                    event.population.isNotEmpty()
                ) {
                    bindings(null, event.population.toList())
                } else {
                    emptyList()
                }
            val seeds = populationSeeds + if (event.cursor == null) changed(event) else emptyList()
            progressed = repository.advanceInvalidation(event, page, seeds) || progressed
        }
        // Every turn reserves scan progress even while demanded work keeps arriving.
        repository.scans(1).firstOrNull()?.let { scan ->
            val page =
                enumerate?.invoke(scan, pageSize) ?: run {
                    val population = repository.population(scan.cursor, pageSize)
                    StoredSeedPage(bindings(scan.key, population), population.lastOrNull() ?: scan.cursor, population.size < pageSize)
                }
            progressed = repository.advanceScan(scan, page.cursor, page.bindings, page.finished) || progressed
        }
        val selected = (repository.work(pageSize) + repository.work(1, foreground = false)).distinctBy { it.key }
        for (work in selected) {
            currentCoroutineContext().ensureActive()
            progressed = run(work) || progressed
        }
        return progressed
    }

    private suspend fun run(work: StoredWork): Boolean {
        if (!repository.attempt(work)) return false
        val view = repository.view(checkNotNull(repository.publication()) { "No active stored publication" }, work.owners)
        try { evaluate(work, view) } catch (waiting: StoredPending) { return false }
        return repository.complete(work, view.result())
    }
}

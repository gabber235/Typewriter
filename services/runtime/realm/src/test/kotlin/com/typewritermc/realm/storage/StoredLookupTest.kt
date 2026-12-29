package com.typewritermc.realm.storage

import com.surrealdb.Surreal
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.string.shouldNotContain

/** That a lookup reads the rows it finds and not every row of its variable, which only shows as slow once there are many. */
val StoredLookupTest by testSuite {
    test("rows are found by their keys, by what they hold and what they point to, and by how long they wait, through an index") {
        Surreal().use { database ->
            database.openTestDatabase("lookup")
            database.execute(checkNotNull(StoredRepository::class.java.getResource("/schema/realm/stored/stored.surql")).readText())
            val given =
                mapOf(
                    "declaration" to "joined",
                    "first" to "=club",
                    "bindings" to listOf("=club"),
                    "path" to "[]",
                ) + ListLookup.entries.associate { it.list to listOf("club", "guild") }
            val asked =
                AddressTable.entries.map { it.asking(bound = true, path = true) to "['joined', '=club']" } +
                    ListLookup.entries.map { it.asking("id") to "= 'guild'" } +
                    (SCANNING to "[false, 'joined']") +
                    listOf(OLDEST_CHANGE, OLDEST_CARRIED).map { it to "> 0" }
            for ((question, access) in asked) {
                val plan = database.query("$question EXPLAIN;", given).take(0).toString()
                withClue("$question gave $plan") {
                    plan shouldContain access
                    plan shouldNotContain "TableScan"
                }
            }
        }
    }
}

package com.typewritermc.engine.paper

import com.typewritermc.playtest.GamePlayer
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.blockers
import com.typewritermc.realm.testing.publicationBlockers
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import java.util.UUID

val StackContentTest by testSuite {
    test("a shared book uses an ordinary stored variable and needs no attempt-specific audience copy") {
        RealmFixture.core(catalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore))).use { realm ->
            realm.withSetup(sharedSetup("e0-shared") {})
            realm.publicationBlockers().shouldBeEmpty()
        }
    }

    test("the books an attempt's copy of its content is written into, applying to its players, block no publication on their own") {
        RealmFixture.core(catalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore))).use { realm ->
            val player = GamePlayer("gv-1", UUID.fromString("00000000-0000-0000-0000-000000000001"))
            realm.withSetup(attemptSetup(AttemptCopy(players = listOf(player), book = "e0-empty-1234abcd")) {})

            realm.blockers().shouldBeEmpty()
        }
    }
}

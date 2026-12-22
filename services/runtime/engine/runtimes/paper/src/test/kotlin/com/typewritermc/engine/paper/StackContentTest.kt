package com.typewritermc.engine.paper

import com.typewritermc.playtest.GamePlayer
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.blockers
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import java.util.UUID

val StackContentTest by testSuite {
    test("shared and editable game books publish together without blockers") {
        RealmFixture.core(catalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore))).use { realm ->
            val player = GamePlayer("gv-1", UUID.fromString("00000000-0000-0000-0000-000000000001"))
            val editable = attemptSetup(AttemptCopy(players = listOf(player), book = "e0-empty-1234abcd")) {}
            realm.withSetup(sharedSetup("e0-shared") {} + editable)

            realm.blockers().shouldBeEmpty()
        }
    }
}

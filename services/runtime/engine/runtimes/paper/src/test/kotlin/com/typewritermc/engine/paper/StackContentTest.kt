package com.typewritermc.engine.paper

import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.blockers
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty

val StackContentTest by testSuite {
    test("the book an attempt's copy of its content is written into blocks no publication on its own") {
        RealmFixture.core(catalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore))).use { realm ->
            realm.withSetup(attemptSetup(AttemptCopy(players = emptyList(), book = "e0-empty-1234abcd")) {})

            realm.blockers().shouldBeEmpty()
        }
    }
}

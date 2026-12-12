package com.typewritermc.playtest.pool

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.harness.v1.wire.PlayerClaim

val ClaimsTest by testSuite {
    val pool = listOf("gv-1", "gv-2", "gv-3", "gv-4")

    test("an attempt gets the pool's first players, as many as it claims") {
        val claims = Claims(pool)

        claims.take(claims.count(count(1))) shouldBe listOf("gv-1")
        claims.take(claims.count(count(3))) shouldBe listOf("gv-1", "gv-2", "gv-3")
    }

    test("a claim for the whole pool gets every player the pool holds, whatever its size") {
        for (size in listOf(2, 3)) {
            val players = pool.take(size)
            val claims = Claims(players)

            claims.take(claims.count(PlayerClaim.WHOLE_POOL)) shouldBe players
        }
    }

    test("a claim for more players than the pool holds is refused with both numbers, and one for none is refused") {
        val claims = Claims(listOf("gv-1"))

        val refused = shouldThrow<IllegalArgumentException> { claims.count(count(3)) }

        refused.message shouldContain "3 players"
        refused.message shouldContain "holds 1"
        shouldThrow<IllegalArgumentException> { claims.count(count(0)) }.message shouldContain "at least 1"
    }

    test("a claim waits while one of its players sits out, and a player beyond it changes nothing") {
        val claims = Claims(pool)
        claims.holdOut("gv-2", Out.LOST_CLIENT)

        claims.take(2) shouldBe null
        claims.take(1) shouldBe listOf("gv-1")
        claims.letBack("gv-2", Out.LOST_CLIENT)
        claims.take(2) shouldBe listOf("gv-1", "gv-2")
    }

    test("a player held out for two reasons goes to no claim until both let it back") {
        val claims = Claims(listOf("gv-1"))
        claims.holdOut("gv-1", Out.LOST_CLIENT)
        claims.holdOut("gv-1", Out.AWAY)

        claims.letBack("gv-1", Out.LOST_CLIENT)
        claims.take(1) shouldBe null
        claims.letBack("gv-1", Out.AWAY)

        claims.take(1) shouldBe listOf("gv-1")
    }
}

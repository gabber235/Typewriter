package com.typewritermc.testing.routes

import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.events.Event
import com.typewritermc.events.Rule
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.Added
import com.typewritermc.stored.Key
import com.typewritermc.stored.Stored
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteContext
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000915")
data class FixtureOpenings(
    @Key val player: Protagonist,
    val count: Int,
) : Stored

@Transaction
context(tx: WriteContext)
fun countOpening(player: Protagonist) {
    val openings = fixtureOpenings(player)
    tx.set(openings, FixtureOpenings(player, (tx.read(openings)?.count ?: 0) + 1))
}

@Rule
suspend fun Added<FixtureBalance>.opened(): Write = CountOpening(value.player)

@TypewriterType(id = "a0000000000000000000000000000944")
data class FixtureNotice(
    val recipient: Protagonist,
) : Stored

@Rule
suspend fun Added<FixtureNotice>.notifyRecipient(): Write = CountOpening(value.recipient)

/** What [player] drew when they were last given a [FixtureNotice]. */
@TypewriterType(id = "a0000000000000000000000000000946")
data class FixtureDraw(
    @Key val player: Protagonist,
    val number: Int,
) : Stored

@Transaction
context(tx: WriteContext)
fun drawNumber(player: Protagonist) = tx.set(fixtureDraw(player), FixtureDraw(player, tx.random.nextInt()))

@Rule
suspend fun Added<FixtureNotice>.drawForRecipient(): Write = DrawNumber(value.recipient)

/** Forgets what the number [variable] holds for [player]. */
@Transaction
context(tx: WriteContext)
fun clearVariable(
    player: Protagonist,
    variable: String,
) = tx.clear(variableValue(ResourceIdentity<Variable<Protagonist, Int>>(ResourceId(variable)), player))

/** Something happened to [protagonist]. */
@TypewriterType(id = "a0000000000000000000000000000945")
data class FixtureHappening(
    val protagonist: Protagonist,
) : Event

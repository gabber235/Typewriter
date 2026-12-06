package com.typewritermc.playtest

import skirout.harness.v1.wire.Answer
import skirout.harness.v1.wire.Ask
import skirout.harness.v1.wire.Message
import skirout.harness.v1.wire.PaperAsk
import skirout.harness.v1.wire.PlayerEvent
import java.util.UUID

/** Answers the session's wait for [player]'s quiet, after first sending [happened] on the way. */
fun ScriptedPool.answerQuiet(
    player: String,
    vararg happened: PlayerEvent,
) {
    val asked = receive<Message.RequestWrapper>().value
    val quiet = Ask.PaperWrapper(PaperAsk.createQuiet(players = listOf(UUID.nameUUIDFromBytes(player.toByteArray()).toString())))
    check(asked.ask == quiet) { "the session asked ${asked.ask}, not $quiet" }
    happened.forEach { send(Message.PlayerEventWrapper(it)) }
    send(Message.createReply(request = asked.id, answer = Answer.QUIET))
}

/** Answers the attempt's end settle as quiet. */
fun ScriptedPool.settleQuiet() {
    val settle = receive<Message.SettleWrapper>().value
    send(Message.createSettled(id = settle.id, covered = listOf()))
}

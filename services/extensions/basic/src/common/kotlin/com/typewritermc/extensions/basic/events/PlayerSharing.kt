package com.typewritermc.extensions.basic.events

import com.typewritermc.engine.views.FollowInvited
import com.typewritermc.engine.views.FollowStarted
import com.typewritermc.events.HasChat
import com.typewritermc.events.Rule

/** Asks the player in chat whether the named panel user may see what they pick. Saying nothing is a no. */
@Rule
fun FollowInvited.ask(chat: HasChat) {
    chat.send("$asker wants to follow what you select, from the Typewriter panel.")
    chat.send("Type \"$ACCEPT $code\" to allow it.")
}

@Rule
fun FollowStarted.tell(chat: HasChat) = chat.send("The Typewriter panel now follows what you select. Type \"$STOP\" to end it.")

/** The invitation's code when [message] accepts one. An ordinary sentence that starts with the word is no answer. */
fun acceptedFollow(message: String): String? = ANSWER.matchEntire(message.trim())?.groupValues?.get(1)

fun stopsFollow(message: String): Boolean = message.trim() == STOP

private const val ACCEPT = "follow"
private const val STOP = "stop following"
private val ANSWER = Regex("$ACCEPT ([A-Z2-9]{6})")

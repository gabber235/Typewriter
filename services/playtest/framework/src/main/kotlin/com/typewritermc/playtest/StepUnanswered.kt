package com.typewritermc.playtest

/** A step waited longer than its limit for an answer of the game; [message] names the step and what it waited for. */
class StepUnanswered internal constructor(
    message: String,
) : AssertionError(message)

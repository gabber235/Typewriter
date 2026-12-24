package com.typewritermc.presentation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.events.Event
import com.typewritermc.expression.Expr
import com.typewritermc.expression.MissingPolicy
import skirout.editor.v1.type_catalog.TypeDefinitionId

/** The value an [EventAction] gives one field of its event. */
class EventActionField
    @GeneratedSdkApi
    constructor(
        val name: String,
        val value: Expr<*, MissingPolicy>,
    )

/**
 * An event a presentation can send, with an expression for each of its fields. Code generation makes one named
 * `<Event>Action` for every concrete event that is not generic, so Kotlin requires every field. An action declares what
 * a click asks for and permits nothing: only an exposed event is sent, and only for a user it permits.
 */
abstract class EventAction<E : Event>
    @GeneratedSdkApi
    constructor(
        val event: TypeDefinitionId,
        val fields: List<EventActionField>,
    )

/**
 * Sends the event of [action] when the user acts. Its values are read once, at the click, and the interaction is
 * unavailable while one of them is missing.
 */
fun emit(action: EventAction<*>): PresentationAction = PresentationAction { state -> state.emit(action) }

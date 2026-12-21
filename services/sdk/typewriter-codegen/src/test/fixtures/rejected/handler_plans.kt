package fixture

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.events.Candidate
import com.typewritermc.events.Event
import com.typewritermc.events.Rule
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.events.Triggered
import com.typewritermc.events.Verdict
import com.typewritermc.events.pass
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Var
import com.typewritermc.library.Page
import com.typewritermc.library.PageElements
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000955")
class Poked : Event

@Rule fun String.notAnEvent() {} // error: A handler's receiver must be an event or a Triggered step.

@Rule fun Poked.answer(): Int = 1 // error: A handler returns a Verdict to decide or Unit to run after the outcome.

@Rule
fun Poked.count(
    times: Int, // error: A handler parameter must be a Candidate, Origin, Outcome, identity, subscription or trait interface.
) {
}

@TypewriterType(id = "a0000000000000000000000000000956")
data class Ticked<S : Any>(
    override val subscription: S,
) : SubscribedEvent<S>

class Loose

// The event carries its subscription, so an object subscription is a Typewriter type like the event.
object Plain

@Rule fun Ticked<Loose>.loose() {} // error: A subscribed event's subscription must be a Typewriter type object or an entry type.

@Rule fun Ticked<Plain>.plain() {} // error: A subscribed event's subscription must be a Typewriter type object or an entry type.

@Rule fun <S : Any> Ticked<S>.anySubscription() {} // error: A subscribed event's subscription must be a Typewriter type object or an entry type.

@TypewriterType(id = "a0000000000000000000000000000951")
class NoteEntry(
    override val page: Ref<PageElements.Element, Page>,
    override val name: String,
    override val placement: GraphPlacement,
    val message: Var<String, DefinitionScope>,
) : Entry

@Rule
fun Triggered<NoteEntry>.note(
    message: String, // error: A handler reads entry values through accessors: read `message` in the body instead of a parameter.
) {
}

@Rule
fun Poked.check(
    note: Candidate<NoteEntry>,
    message: String, // error: A handler reads entry values through accessors: read `note.message` in the body instead of a parameter.
) {
}

@TypewriterType(id = "a0000000000000000000000000000952")
class Reply(
    val text: String,
    val recordPath: Int, // error: A record field cannot be named `recordPath`: `RecordScope.recordPath` hides its accessor; rename the field.
    val role: String, // error: A record field cannot be named `role`: `Layout.role` hides its accessor; rename the field.
    val subject: String, // error: A record field cannot be named `subject`: `Layout.subject` hides its accessor; rename the field.
    val context: String, // error: A record field cannot be named `context`: `Layout.context` hides its accessor; rename the field.
)

@TypewriterType(id = "a0000000000000000000000000000953")
class ClashEntry(
    override val page: Ref<PageElements.Element, Page>,
    override val name: String,
    override val placement: GraphPlacement,
    val context: String, // error: A record field cannot be named `context`: `Values.context` hides its accessor; rename the field.
    val reader: Int, // error: A record field cannot be named `reader`: `Values.reader` hides its accessor; rename the field.
    val priority: Int, // error: A record field cannot be named `priority`: `Candidate.priority` hides its accessor; rename the field.
    val event: String, // error: A record field cannot be named `event`: `Triggered.event` hides its accessor; rename the field.
) : Entry

// Overloads on one receiver would share one plan, so the second is named apart.
@Rule fun Poked.react(origin: com.typewritermc.events.Origin) {}

@Rule
fun Poked.react(outcome: com.typewritermc.events.Outcome<Poked>) {} // error: Handler `react` would share the plan Poked_reactHandler with another handler on the same receiver; rename one of them.

@Rule
fun Poked.decideLate(
    outcome: com.typewritermc.events.Outcome<Poked>, // error: A verdict handler decides the outcome, so only an after handler takes it.
): Verdict = pass()

@Rule
fun Poked.everyone(
    players: List<com.typewritermc.identity.Protagonist>, // error: A handler parameter must be a Candidate, Origin, Outcome, identity, subscription or trait interface.
) {
}

@Rule
fun Poked.another(
    other: Event, // error: A handler parameter must be a Candidate, Origin, Outcome, identity, subscription or trait interface.
) {
}

@TypewriterType(id = "a0000000000000000000000000000954")
class WatchEntry<E : Event>(
    override val page: Ref<PageElements.Element, Page>,
    override val name: String,
    override val placement: GraphPlacement,
    val armed: Var<Boolean, DefinitionScope>,
) : Entry

@Rule
fun Poked.watched(
    watch: Candidate<WatchEntry<Ticked<Loose>>>, // error: A Candidate's entry type arguments must be `*` or the handler's event.
) {
}

@Rule fun Triggered<WatchEntry<Poked>>.armed() {} // error: A Triggered step's entry type arguments must be `*` or type parameters of the handler.

object Rules {
    @Rule fun Poked.inside() {} // error: A handler must be a top level function, so its plan can call it.
}

@Rule private fun Poked.hidden() {} // error: A handler must not be private, so its plan can call it.

@Rule
fun Poked.transfer(
    sender: com.typewritermc.identity.Protagonist,
    recipient: com.typewritermc.identity.Protagonist, // error: Ambiguous identity binding for recipient and sender. Specify distinct roles.
) {}

@file:JvmName("EventShapes")

package fixture

import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.DiscoveryDomains
import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.discovery.GeneratedProviderLoader
import com.typewritermc.elements.Entry
import com.typewritermc.events.EnginePartDependencies
import com.typewritermc.events.Event
import com.typewritermc.events.EventShape
import com.typewritermc.events.EventSubject
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterType
import java.nio.file.Path
import kotlin.reflect.KClass

@TypewriterType(id = "a0000000000000000000000000000941")
data class Waved(
    val player: Protagonist,
    val times: Int,
) : Event

@TypewriterType(id = "a0000000000000000000000000000942")
data class Reconnected(
    val player: Protagonist,
    val session: Session,
) : Event

@TypewriterType(id = "a0000000000000000000000000000943")
data class Ticked(
    val count: Int,
) : Event

// An event without fields is an object, and has a shape like any event.
@TypewriterType(id = "a0000000000000000000000000000944")
data object Started : Event

@TypewriterType(id = "a0000000000000000000000000000951")
data class Duel(
    val attacker: Protagonist,
    val defender: Protagonist,
) : Event

@TypewriterType(id = "a0000000000000000000000000000886")
data class SubjectDuel(
    @property:EventSubject val attacker: Protagonist,
    val defender: Protagonist,
) : Event

@TypewriterType(id = "a0000000000000000000000000000952")
data class Rang<S : Any>(
    override val subscription: S,
    override val resource: ResourceIdentity<Entry>?,
    val player: Protagonist,
) : SubscribedEvent<S>

fun main(args: Array<String>) {
    val deployment =
        GeneratedProviderLoader().load(
            artifacts = listOf(GeneratedProviderArtifact(ArtifactId("fixture:event-shapes"), Path.of(args.single()))),
            facts = DeploymentFacts(),
            domain = DiscoveryDomains.Execution,
            acceptedKinds = setOf(GeneratedProviderKind.EnginePart),
            parentClassLoader = requireNotNull(Waved::class.java.classLoader),
        )
    deployment.use {
        val noDependencies =
            object : EnginePartDependencies {
                override fun <T : Any> get(type: KClass<T>): T = error("no ${type.simpleName}")
            }
        val shapes =
            it.providers.engineParts
                .filter { part -> EventShape::class in part.binds }
                .map { part -> part.create(noDependencies) as EventShape<*> }
                .associateBy { shape -> shape.event }
        check(shapes.keys == setOf(SubjectDuel::class, Duel::class, Waved::class, Reconnected::class, Ticked::class, Started::class, Rang::class)) { shapes.keys.toString() }

        val steve = Protagonist(PrincipalId(PrincipalId.MINECRAFT, "steve"))
        val session = Session(steve, SessionId("first"))

        val sam = Protagonist(PrincipalId(PrincipalId.MINECRAFT, "sam"))
        @Suppress("UNCHECKED_CAST")
        val duel = shapes.getValue(Duel::class) as EventShape<Duel>
        check(duel.identities(Duel(steve, sam)) == mapOf("attacker" to steve, "defender" to sam))

        // The only identity field is the subject.
        @Suppress("UNCHECKED_CAST")
        val waved = shapes.getValue(Waved::class) as EventShape<Waved>
        check(waved.subject(Waved(steve, 3)) == steve) { "the protagonist is the subject" }
        check(waved.identities(Waved(steve, 3)) == mapOf("player" to steve)) { "one identity field" }
        check(waved.subjectType == Protagonist::class) { "a source of waves is served per protagonist" }

        // Two identity fields of different kinds: both are identities, neither is the only one.
        @Suppress("UNCHECKED_CAST")
        val reconnected = shapes.getValue(Reconnected::class) as EventShape<Reconnected>
        check(reconnected.identities(Reconnected(steve, session)) == mapOf("player" to steve, "session" to session)) { "every identity field" }
        check(reconnected.subject(Reconnected(steve, session)) == null) { "no only identity field" }
        check(reconnected.subjectType == null) { "no subject kind without an only identity field" }

        // An event without identity fields has no subject.
        @Suppress("UNCHECKED_CAST")
        val ticked = shapes.getValue(Ticked::class) as EventShape<Ticked>
        check(ticked.subject(Ticked(1)) == null) { "a tick has no subject" }
        check(ticked.identities(Ticked(1)).isEmpty()) { "a tick has no identities" }
        check(ticked.subjectType == null) { "a tick is served without a subject" }

        @Suppress("UNCHECKED_CAST")
        val selected = shapes.getValue(SubjectDuel::class) as EventShape<SubjectDuel>
        val actor = Protagonist(PrincipalId("minecraft", "actor"))
        val other = Protagonist(PrincipalId("minecraft", "other"))
        check(selected.subject(SubjectDuel(actor, other)) == actor)
        check(selected.subjectType == Protagonist::class)

        // The entry it was raised for is not whom it is about.
        @Suppress("UNCHECKED_CAST")
        val rang = shapes.getValue(Rang::class) as EventShape<Rang<*>>
        val bell = Rang("bell", ResourceIdentity(ResourceId("bell")), steve)
        check(rang.subject(bell) == steve) { "the entry is no subject" }
        check(rang.identities(bell) == mapOf("player" to steve)) { "the entry is no identity of the event" }

        @Suppress("UNCHECKED_CAST")
        val started = shapes.getValue(Started::class) as EventShape<Started>
        check(started.subject(Started) == null) { "an object event has no subject" }
    }
}

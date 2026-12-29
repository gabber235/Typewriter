package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.of
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.events.ChosenOverrides
import com.typewritermc.events.DeadlineLinks
import com.typewritermc.events.VariableLinks
import com.typewritermc.events.VariableOverrideFields
import com.typewritermc.events.VariableOverrides
import com.typewritermc.formula.chain.ListedParameter
import com.typewritermc.formula.check.PROTAGONIST_SLOT
import com.typewritermc.formula.check.shown
import com.typewritermc.formula.execution.OverrideLine
import com.typewritermc.formula.execution.keptParts
import com.typewritermc.formula.execution.overriddenField
import com.typewritermc.formula.execution.overrideLines
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulasIn
import com.typewritermc.formula.values.PriorityOf
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.library.BookFields
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.Singletons
import com.typewritermc.realm.authoring.bookOf
import com.typewritermc.realm.authoring.linksAtEnd
import com.typewritermc.realm.authoring.tracked
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What is wrong with the override [resource]: a variable of another book or without the chosen field, a line about no key or
 * of the wrong type, an audience above it that no key can be inside, another override with the same priority, and events that
 * can never hear of it. Read through [EntryFindings].
 */
internal data class OverrideFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val variable = overriddenBy(resource) ?: return emptyList()
        val keys = keysOf(variable) ?: return emptyList()
        val lines = valuesOf(reads).overrideLines(resource)
        return listOfNotNull(anotherBook(variable), field(variable)) +
            lines.mapNotNull { line(it, variable, keys) } +
            audience(variable, keys, lines) +
            listOfNotNull(samePriority(variable, lines), unheard(variable, keys, lines))
    }

    /**
     * An event the realm runs hears of an override from the servers, which can name every player they have but not everything
     * else a key can be. So one that is about all of those starts nothing. Neither does a player see something of the game
     * that they have several of, such as the slots of their hotbar.
     */
    context(reads: RealmReads)
    private fun unheard(
        variable: ResourceId,
        keys: List<ListedParameter>,
        lines: List<OverrideLine>,
    ): ContentFinding? {
        val open = keys.filter { key -> key.type != PLAYER && lines.none { it.key == key.id } }.ifEmpty { return null }
        val every = open.joinToString(" and ") { "`${it.name}`" }
        val at = VariableOverrideFields.keys.path.on(resource)
        if (valuesOf(reads).isGiven(variable)) {
            val message = "This is about every $every, so no player sees it. Choose which one in For."
            return ContentFinding(OVERRIDE_UNHEARD, message, at, severity = DiagnosticSeverity.WARNING)
        }
        val events =
            linksAtEnd(variable, VariableLinks.id, TraversalDirection.REVERSE).map { it.first }.filter { runsWhen(it) != RUNS_WHEN_SAVED } +
                linksAtEnd(variable, DeadlineLinks.id, TraversalDirection.REVERSE).map { it.first }
        if (events.isEmpty()) return null
        val names = events.map { "`${nameOf(it)}`" }.sorted().joinToString(" and ")
        val message = "This is about every $every, so $names cannot start because of it. Choose which one in For."
        return ContentFinding(OVERRIDE_UNHEARD, message, at, severity = DiagnosticSeverity.WARNING)
    }

    /** Another override of the same value that is not above or below this one, so nobody chose which of them counts. */
    context(reads: RealmReads)
    private fun samePriority(
        variable: ResourceId,
        lines: List<OverrideLine>,
    ): ContentFinding? {
        val priority = priorityOf(resource)
        val field = valuesOf(reads).overriddenField(resource)
        val equals =
            overridesOf(variable).filter {
                it != resource && valuesOf(reads).overriddenField(it) == field &&
                    priorityOf(it) == priority && lines.canMeet(valuesOf(reads).overrideLines(it))
            }
        if (equals.isEmpty()) return null
        val names = equals.map { "`${nameOf(it)}`" }.sorted().joinToString(" and ")
        val message = "$names also changes `${nameOf(
            variable,
        )}`, with the same priority. Give one of them a higher one, so you choose which counts."
        return ContentFinding(OVERRIDE_PRIORITY, message, ValueLocation.of(resource), severity = DiagnosticSeverity.WARNING)
    }

    /** Whether these lines and [others] can be about the same one: no key has a fixed value here and another one there. */
    context(reads: RealmReads)
    private fun List<OverrideLine>.canMeet(others: List<OverrideLine>): Boolean =
        none { line ->
            val fixed = line.fixed() ?: return@none false
            others.any { other -> other.key == line.key && other.fixed().let { it != null && it != fixed } }
        }

    /** What this line holds when that is the same for everyone. */
    context(reads: RealmReads)
    private fun OverrideLine.fixed(): DataValue? {
        val reading = reads.read(FormulasIn(at)).any { reads.read(CheckFormula(it.at))?.reads?.isPure == false }
        return if (reading) null else (valuesOf(reads).value(at) as? Availability.Available)?.value
    }

    context(reads: RealmReads)
    private fun anotherBook(variable: ResourceId): ContentFinding? {
        if (canChange(resource, variable)) return null
        val message = "`${nameOf(variable)}` is in another book. An override can only change a variable of its own book."
        return ContentFinding(OVERRIDE_BOOK, message, VariableOverrideFields.variable.path.on(resource))
    }

    context(reads: RealmReads)
    private fun field(variable: ResourceId): ContentFinding? {
        val parts = keptParts(variable)
        val chosen = valuesOf(reads).overriddenField(resource)
        if (parts.any { it.id == chosen }) return null
        val at = VariableOverrideFields.field.path.on(resource)
        val message =
            when {
                parts.isEmpty() -> "`${nameOf(variable)}` holds nothing that can be changed."
                chosen.isEmpty() -> "Choose which field of `${nameOf(variable)}` this changes."
                else -> "`${nameOf(variable)}` no longer has the field this changes."
            }
        return ContentFinding(OVERRIDE_FIELD, message, at)
    }

    context(reads: RealmReads)
    private fun line(
        line: OverrideLine,
        variable: ResourceId,
        keys: List<ListedParameter>,
    ): ContentFinding? {
        val key = keys.firstOrNull { it.id == line.key }
        if (key == null) {
            val message = "`${nameOf(variable)}` no longer has the key this line is about."
            return ContentFinding(OVERRIDE_KEY, message, line.at, severity = DiagnosticSeverity.WARNING)
        }
        if (tracked().typeCatalog.isReadableAs(line.type, key.type)) return null
        return ContentFinding(OVERRIDE_KEY, "`${key.name}` is ${shown(key.type)}, not ${shown(line.type)}.", line.at)
    }

    /** What the audiences above it, or that there are none, make impossible. */
    context(reads: RealmReads)
    private fun audience(
        variable: ResourceId,
        keys: List<ListedParameter>,
        lines: List<OverrideLine>,
    ): List<ContentFinding> {
        val inside = lines.filter { it.readsWhoIsInside() }
        val parents = liveParentsOf(resource)
        if (parents.isEmpty()) {
            return inside.map {
                ContentFinding(OVERRIDE_INSIDE, "This override hangs under no audience, so nobody is `$PROTAGONIST_SLOT` here.", it.at)
            }
        }
        val at = VariableOverrideFields.variable.path.on(resource)
        val players = keys.filter { it.type == PLAYER }
        val problem =
            when {
                players.isEmpty() -> {
                    "Under an audience, an override can only change a variable with a player among its keys. `${nameOf(
                        variable,
                    )}` has none."
                }

                players.size > 1 && inside.isEmpty() -> {
                    val names = players.joinToString(" or ") { "`${it.name}`" }
                    "Say whether $names is the player inside the audience: fill in `$PROTAGONIST_SLOT` for that key."
                }

                else -> {
                    null
                }
            }
        val book = bookOf(resource)
        val elsewhere =
            parents.filter { bookOf(it) != book }.map {
                "`${nameOf(it)}` is in another book. An override can only hang under an audience of its own book."
            }
        return listOfNotNull(problem?.let { ContentFinding(OVERRIDE_INSIDE, it, at) }) +
            elsewhere.map { ContentFinding(OVERRIDE_BOOK, it, ValueLocation.of(resource)) }
    }

    context(reads: RealmReads)
    private fun OverrideLine.readsWhoIsInside(): Boolean =
        reads.read(FormulasIn(at)).any { site ->
            reads
                .read(CheckFormula(site.at))
                ?.reads
                ?.context
                .orEmpty()
                .contains(PROTAGONIST_SLOT)
        }
}

/** Whether an override can be at an end of this relation, so [letsOverride] has something to say about its links. */
internal fun RelationContract.concernsOverrides(): Boolean =
    id == VariableOverrides.id || id == ChosenOverrides.id || LIVE_NEEDS in families

/**
 * Whether a link of this relation from [first] to [second] leaves an override nothing wrong: one to a variable of its book,
 * which has a player among its keys when the override is under an audience, or one to it from an audience, likewise. An event
 * can only choose an override of the variable it follows.
 */
context(reads: RealmReads)
internal fun RelationContract.letsOverride(
    first: ResourceId,
    second: ResourceId,
): Boolean {
    if (id == VariableOverrides.id) {
        return canChange(first, second) && (liveParentsOf(first).isEmpty() || hasPlayerKey(second))
    }
    if (id == ChosenOverrides.id) return overriddenBy(second) == followedBy(first)
    val variable = overriddenBy(second) ?: return true
    return bookOf(first) == bookOf(second) && hasPlayerKey(variable)
}

context(reads: RealmReads)
private fun hasPlayerKey(variable: ResourceId): Boolean = keysOf(variable).orEmpty().any { it.type == PLAYER }

/** The variable the override [resource] changes, or null when it is no override or names none. */
context(reads: RealmReads)
internal fun overriddenBy(resource: ResourceId): ResourceId? =
    linksAtEnd(resource, VariableOverrides.id, TraversalDirection.FORWARD).singleOrNull()?.second

/** The priority set closest to the entry [resource]. */
context(reads: RealmReads)
internal fun priorityOf(resource: ResourceId): Int =
    reads
        .read(Singletons.row(ConfigurationsDefinition.id))
        ?.values
        ?.singleOrNull()
        ?.let { reads.read(PriorityOf(it, resource)) } ?: 0

/** Every override of the variable [resource]. */
context(reads: RealmReads)
internal fun overridesOf(resource: ResourceId): List<ResourceId> =
    linksAtEnd(resource, VariableOverrides.id, TraversalDirection.REVERSE).map { it.first }

/**
 * The condition of the book of the override [resource], which is asked about the player its variable is kept for or who is in
 * the audience above it. Null when there is no such player, and for any other resource.
 */
context(reads: RealmReads)
internal fun bookConditionOf(resource: ResourceId): ValueLocation? {
    val variable = overriddenBy(resource) ?: return null
    if (!isForPlayer(variable) && liveParentsOf(resource).isEmpty()) return null
    return bookOf(resource)?.let { BookFields.condition.path.on(it) }
}

/** Whether the override [resource] is allowed to change [variable]: one of its own book, or what the game gives, which is in none. */
context(reads: RealmReads)
private fun canChange(
    resource: ResourceId,
    variable: ResourceId,
): Boolean = bookOf(variable).let { it == null || it == bookOf(resource) }

private const val OVERRIDE_BOOK = "override_book"
private const val OVERRIDE_FIELD = "override_field"
private const val OVERRIDE_KEY = "override_key"
private const val OVERRIDE_INSIDE = "override_inside"
private const val OVERRIDE_PRIORITY = "override_priority"
private const val OVERRIDE_UNHEARD = "override_unheard"

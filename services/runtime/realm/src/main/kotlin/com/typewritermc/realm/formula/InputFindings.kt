package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.events.StoredVariableDefinition
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.chain.chainField
import com.typewritermc.formula.chain.filledIn
import com.typewritermc.formula.check.shown
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.realm.authoring.LinkJudgements
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.replacedInputs
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.unwrapNamed
import skirout.editor.v1.checking.MissedOutput
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What is wrong with the inputs of the entry [resource], and with what each of its links fills in for the inputs of the
 * entry it leads to. A link holds what it fills in, so that is reported here, on the entry the link starts from.
 */
internal data class InputFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> = nameFindings(resource) + keptFindings(resource) + linkFindings(resource)
}

/** The names of inputs that a formula could not tell from something else, or could not write at all. */
context(reads: RealmReads)
private fun nameFindings(resource: ResourceId): List<ContentFinding> {
    val type = tracked().configuredType(resource) ?: return emptyList()
    val gives = namesGiven(resource)
    val needed = declaredChains().needed(type).map { it.name }
    return inputListsOf(resource, type).flatMap { (list, value) ->
        val seen = needed.toHashSet()
        (value.unwrapNamed() as? DataValue.ListValueWrapper)?.value?.items.orEmpty().mapNotNull { item ->
            val at = list.copy(path = list.path.item(item.id).field(Parameter::name.name))
            val name = ((tracked().authoredValue(at) as? Availability.Available)?.value as? DataValue.StringValueWrapper)?.value
            val message =
                when {
                    name == null -> null
                    name.isBlank() -> "An input needs a name."
                    !seen.add(name) -> "Another input is already called `$name`."
                    name in gives -> "This entry itself gives `$name` to what comes after it."
                    isVariable(resource, name) -> "A variable is already called `$name`."
                    else -> null
                }
            message?.let { ContentFinding(INPUT_NAME, it, at) }
        }
    }
}

/** Each `let` that goes on from [resource] by a name that something else it gives already has. */
context(reads: RealmReads)
private fun keptFindings(resource: ResourceId): List<ContentFinding> {
    val kept = reads.read(LeftByChangesOf(resource)).kept.ifEmpty { return emptyList() }
    val type = tracked().configuredType(resource) ?: return emptyList()
    val inputs = reads.read(InputsOf(resource)).mapTo(hashSetOf()) { it.name }
    val gives = namesGiven(resource)
    val at = ValueLocation.of(resource, ValuePath.root.field(checkNotNull(declaredChains().keepingField(type))))
    return kept.mapNotNull { name ->
        val message =
            when (name) {
                in gives -> "This entry itself gives `$name` to what comes after it, so this `let` needs another name."
                in inputs -> "An input of this entry is called `$name`, so this `let` needs another name."
                else -> null
            }
        message?.let { ContentFinding(KEPT_NAME, it, at) }
    }
}

/** Whether the formulas of [resource] read a variable by [name], of their own book or of one it imports. */
context(reads: RealmReads)
internal fun isVariable(
    resource: ResourceId,
    name: String,
): Boolean {
    val at = ValueLocation.of(resource)
    val near =
        levelsAt(at).flatten().flatMap {
            reads
                .read(ScopeNames.row(it.named(name)))
                .orEmpty()
                .values
                .flatten()
        }
    return (near + importedNamesAt(at)[name].orEmpty()).any { held ->
        tracked().configuredType(held)?.let { tracked().typeCatalog.isNominalSubtype(it, StoredVariableDefinition.id) } == true
    }
}

/** Each input a link of [resource] leaves empty or fills in with the wrong type, and each it fills in for nothing. */
context(reads: RealmReads)
private fun linkFindings(resource: ResourceId): List<ContentFinding> {
    val chains = extensions.chains.relations
    val missed = reads.read(MissedAlong(resource)).groupBy { it.field to it.target }
    return reads.read(LinkJudgements.rows(listOf(resource))).values.flatMap { judged ->
        val link = judged.projection?.takeIf { it.contract in chains && it.first == resource } ?: return@flatMap emptyList()
        val stored = link.firstLocation ?: return@flatMap emptyList()
        // A link is a record that holds where it leads beside what it fills in.
        val at = ValueLocation.of(resource, ValuePath(segments = stored.segments.dropLast(1)))
        val given = (tracked().authoredValue(at) as? Availability.Available)?.value?.filledIn().orEmpty()
        val inputs = reads.read(InputsOf(link.asking)).associateBy { it.key }
        val current = tracked().replacedInputs(link)
        val filled = given.map { it.copy(input = current(it.input)) }
        val target by lazy { nameOf(link.asking) }
        val missing =
            inputs.values
                .filter { input -> input.isNeeded && filled.none { it.input == input.key } }
                .map {
                    ContentFinding(
                        LINK_INPUT_MISSING,
                        "`$target` needs `${it.name}` (${shown(it.type)}), which this link does not fill in.",
                        at,
                    )
                }
        missing +
            missed[link.chainField to link.asking].orEmpty().missedAt(at) +
            filled.mapNotNull { value ->
                val item = at.copy(path = at.path.field(value.field).item(value.item))
                val input = inputs[value.input] ?: return@mapNotNull unknown(target, item)
                if (tracked().typeCatalog.isReadableAs(value.type, input.type)) return@mapNotNull null
                val message = "`$target` takes `${input.name}` as ${shown(input.type)}, not as ${shown(value.type)}."
                ContentFinding(LINK_INPUT_TYPE, message, item)
            }
    }
}

/** One finding for each value entries further on read and the link at [at] does not bring, whichever of them read it. */
context(reads: RealmReads)
private fun List<MissedOutput>.missedAt(at: ValueLocation): List<ContentFinding> =
    groupBy { Triple(it.producer, it.name, it.called) }.map { (value, missed) ->
        val (producer, _, called) = value
        val readers = missed.map { "`${nameOf(it.reader)}`" }.distinct().sorted()
        val use = if (readers.size == 1) "uses" else "use"
        val message = "${readers.joinToString(
            " and ",
        )} $use `$called` of `${nameOf(producer)}`, which this link does not bring."
        ContentFinding(LINK_MISSES, message, at, severity = DiagnosticSeverity.WARNING)
    }

/** The engine passes over a value nothing asks for, so it is only something to tidy up. */
private fun unknown(
    target: String,
    at: ValueLocation,
) = ContentFinding(LINK_INPUT_UNKNOWN, "`$target` no longer has the input this fills in.", at, severity = DiagnosticSeverity.WARNING)

private const val INPUT_NAME = "input_name"
private const val KEPT_NAME = "kept_name"
private const val LINK_INPUT_MISSING = "link_input_missing"
private const val LINK_MISSES = "link_misses"
private const val LINK_INPUT_TYPE = "link_input_type"
private const val LINK_INPUT_UNKNOWN = "link_input_unknown"

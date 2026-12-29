package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.events.KEPT_VALUE
import com.typewritermc.events.PREVIOUS_VALUE
import com.typewritermc.events.StoredVariableFields
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.chain.parameters
import com.typewritermc.formula.execution.holdsFields
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.identity.IdDefinition
import com.typewritermc.identity.IdentityDefinition
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.named
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What is wrong with the keys of the variable [resource]: one without a name or with the name of another, one of a type
 * whose values cannot tell one row from another for certain, a thing of a variable without fields, and a second `Id` or one
 * without fields to make. A key that leads back to this variable has no type, so that is found there. Read through
 * [EntryFindings].
 */
internal data class KeyFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val list = StoredVariableFields.keys.path.on(resource)
        val names = hashSetOf<String>()
        var made = false
        return (read(list)?.unwrapNamed() as? DataValue.ListValueWrapper)?.value?.items.orEmpty().flatMap { item ->
            val key = list.path.item(item.id)
            val at = key.field(Parameter::type.name).on(resource)
            val type = (read(at) as? DataValue.TypeUseWrapper)?.value
            val problem = type?.let { typeProblem(it, second = made) }
            if (type == ID) made = true
            listOfNotNull(
                nameFinding(key.field(Parameter::name.name).on(resource), names),
                problem?.let { ContentFinding(KEY_TYPE, it, at) },
            )
        }
    }

    context(reads: RealmReads)
    private fun nameFinding(
        at: ValueLocation,
        taken: MutableSet<String>,
    ): ContentFinding? {
        val name = (read(at) as? DataValue.StringValueWrapper)?.value ?: return null
        return when {
            name.isBlank() -> ContentFinding(KEY_NAME, "A key needs a name.", at)
            name in KEPT -> ContentFinding(KEY_NAME, "A key cannot be called `$name`, since that is what is kept for the keys.", at)
            !taken.add(name) -> ContentFinding(KEY_NAME, "Another key is already called `$name`.", at)
            else -> null
        }
    }

    context(reads: RealmReads)
    private fun typeProblem(
        type: TypeUse,
        second: Boolean,
    ): String? {
        if (type == ID) return idProblem(second)
        valuesOf(reads).catalog.unfitForKey(type)?.let { unfit ->
            return "A key cannot be ${if (unfit.inside) "a type that holds " else ""}${unfit.what}.${unfit.advice}"
        }
        return thingProblem(listOf(type))
    }

    context(reads: RealmReads)
    private fun idProblem(second: Boolean): String? =
        when {
            second -> "Another key is already an `Id`, and one is enough to tell each from the others."
            holdsFields(resource) || !valuesOf(reads).writable(resource) -> null
            else -> "An `Id` is for a variable with fields, since a change makes each one."
        }

    context(reads: RealmReads)
    private fun read(at: ValueLocation): DataValue? = (tracked().authoredValue(at) as? Availability.Available)?.value
}

/** [what] keeps a type from being a key, in words, and [advice] is what to do. It is the type itself, or [inside] a value of it. */
private data class UnfitForKey(
    val what: String,
    val inside: Boolean,
    val advice: String = "",
)

/**
 * What keeps [type] from being a key, or null when it can be one. Two values that look the same must be the same key, so
 * nothing with a fraction is one, nor what holds any number of values. Kotlin can keep a value for a set of identities, which
 * is not offered to creators.
 */
private fun CheckedCatalog.unfitForKey(
    type: TypeUse,
    seen: MutableSet<TypeUse> = hashSetOf(),
): UnfitForKey? =
    when {
        type is TypeUse.NullableWrapper -> itself("a value that may be missing")
        type is TypeUse.FunctionWrapper -> itself("a function")
        isIdentity(type) || !seen.add(type) -> null
        else -> (resolve(type) as? Resolution.Ready)?.value?.let { unfitShape(it, seen) }
    }

private fun CheckedCatalog.unfitShape(
    type: CheckedType,
    seen: MutableSet<TypeUse>,
): UnfitForKey? =
    when (val shape = type.schema.representation) {
        is ResolvedRepresentation.ScalarWrapper -> {
            unfitScalar(shape.value.kind)?.let(::itself)
        }

        is ResolvedRepresentation.SequenceWrapper -> {
            itself(if (shape.value.kind == CollectionKind.SET) "a set" else "a list")
        }

        is ResolvedRepresentation.MappingWrapper -> {
            itself("a map")
        }

        is ResolvedRepresentation.RecordWrapper -> {
            // An open record says too little by itself: an item has only its amount, and what a plugin gives it is in its forms.
            (sequenceOf(type) + concreteForms(type))
                .flatMap { it.schema.fields }
                .firstNotNullOfOrNull { heldIdentity(it.type) ?: unfitForKey(it.type, seen) }
                ?.copy(inside = true)
        }

        else -> {
            null
        }
    }

private fun itself(what: String) = UnfitForKey(what, inside = false)

/**
 * That a key holds the identity [type], or null when it is none. A row is found by the identities that are its keys when
 * one of them ends, so one inside a key would leave it behind.
 */
private fun CheckedCatalog.heldIdentity(type: TypeUse): UnfitForKey? {
    if (!isIdentity(type)) return null
    val isPlayer = type.named?.definition == ProtagonistDefinition.id
    val (what, called) = if (isPlayer) "a player" to "player" else "an identity" to "identity"
    return UnfitForKey(what, inside = true, advice = " Make the $called a key of its own.")
}

private fun CheckedCatalog.isIdentity(type: TypeUse): Boolean =
    type.named?.let { isNominalSubtype(it.definition, IdentityDefinition.id) } == true

private fun unfitScalar(kind: ScalarKind): String? =
    when (kind) {
        is ScalarKind.FloatWrapper, ScalarKind.DECIMAL -> "a number with a fraction"
        ScalarKind.BYTES -> "raw data"
        ScalarKind.TYPE -> "a type"
        ScalarKind.VALUE_LOCATION -> "a place in the content"
        else -> null
    }

private val ID = IdDefinition.id.use()

/** What rows, requirements and events call what is kept, beside the keys. */
private val KEPT = setOf(KEPT_VALUE, PREVIOUS_VALUE)

private const val KEY_NAME = "key_name"
private const val KEY_TYPE = "key_type"

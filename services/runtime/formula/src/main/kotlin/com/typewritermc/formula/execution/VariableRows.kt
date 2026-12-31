package com.typewritermc.formula.execution

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.root
import com.typewritermc.events.VARIABLE_ROW
import com.typewritermc.formula.FieldOf
import com.typewritermc.formula.FieldOfDefinition
import com.typewritermc.formula.Fields
import com.typewritermc.formula.FieldsDefinition
import com.typewritermc.formula.HeldField
import com.typewritermc.formula.OneValue
import com.typewritermc.formula.OneValueDefinition
import com.typewritermc.formula.RecordValue
import com.typewritermc.formula.books.useOf
import com.typewritermc.formula.books.usedBookType
import com.typewritermc.formula.chain.parameters
import com.typewritermc.formula.check.readType
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.toFormulaValue
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.identity.IdDefinition
import com.typewritermc.identity.Identity
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.OwningKey
import com.typewritermc.identity.PlainKey
import com.typewritermc.identity.Thing
import com.typewritermc.identity.ThingDefinition
import com.typewritermc.identity.ThingKey
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.KeyValue
import com.typewritermc.stored.Keys
import com.typewritermc.stored.OF_USE
import com.typewritermc.stored.ONLY_KEY
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.keysOfUse
import com.typewritermc.stored.usePathOf
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.named
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.toValueAny
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.compiled_content.StoredExport
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

// What a variable keeps, read from its content, and how its rows are found. Prediction, the realm and every formula go
// through here, so they mean the same row.

/**
 * One key of a variable: what a formula calls it and gives it, and what the rows call it, which stays when it is renamed. The
 * rows call an only key the same whichever it is, and its [id] is that of its item in the list of keys.
 */
internal data class VariableKey(
    val id: String,
    val role: String,
    val name: String,
    val type: TypeUse,
)

/** What a variable holds for each set of its keys. */
internal sealed interface VariableHolds {
    /** One value of [type], which reads the field at [default] until something is stored. */
    data class One(
        val type: TypeUse,
        val default: ValueLocation,
    ) : VariableHolds {
        /** What stands for this value where a field has its id. */
        val id: String get() = ""
    }

    /** The [fields] of a thing. */
    data class Things(
        val fields: List<ThingField>,
    ) : VariableHolds
}

/** One field of a thing. Its rows call it [id], which stays when it is renamed. */
internal data class ThingField(
    val id: String,
    val name: String,
    val type: TypeUse,
    val default: ValueLocation,
)

/** The stored fields of one thing by their id. A field that was never written is not among them, and reads its default. */
data class StoredFields(
    val values: Map<String, DataValue> = emptyMap(),
)

/** What the variable [resource] holds, or null while its creator did not say, or when it is no variable. */
internal data class HoldsOf(
    override val resource: ResourceId,
) : ResourceKey(),
    Query<ValueSource, VariableHolds?> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): VariableHolds? = valuesOf(reads).variableHolds(resource)
}

/**
 * What the variable [resource] gives while nothing is stored: its default, or that of every field by name, each as [read]
 * from where it is written.
 */
context(reads: QueryReads<ValueSource>)
fun startOf(
    resource: ResourceId,
    read: (ValueLocation) -> Evaluation<Any?>,
): Evaluation<Any?> =
    when (val holds = reads.read(HoldsOf(resource))) {
        null -> {
            Evaluation.NotEvaluated
        }

        is VariableHolds.One -> {
            read(holds.default)
        }

        is VariableHolds.Things -> {
            val starts = holds.fields.associate { it.name to read(it.default) }
            starts.values.firstOrNull { it !is Evaluation.Value }
                ?: Evaluation.Value(RecordValue(fieldsType(resource), starts.mapValues { (it.value as Evaluation.Value).value }))
        }
    }

internal fun ValueReads.storedExport(resource: ResourceId): StoredExport? = (exportOf(resource) as? CompiledExport.StoredWrapper)?.value

/** Where the default of the one value of the variable [resource] sits, or null when it holds no single value. */
internal fun ValueReads.defaultOf(resource: ResourceId): ValueLocation? = (variableHolds(resource) as? VariableHolds.One)?.default

/** The fields this stored row keeps. One from when its variable held a single value is refused. */
internal fun DataValue.storedFields(): StoredFields {
    val row = requireNotNull(this as? DataValue.RecordWrapper) { INVALID_ROW }
    return StoredFields(row.value.fields.associate { it.name to it.value })
}

/** What is refused with when a row does not fit the types its variable has by now. */
internal const val INVALID_ROW = "Invalid stored variable value"

private fun ValueReads.variableHolds(resource: ResourceId): VariableHolds? {
    val path = storedExport(resource)?.holds ?: return null
    val held = (value(ValueLocation(resource = resource, path = path)) as? Availability.Available)?.value as? DataValue.NamedWrapper
    val type = held?.value?.actualType ?: return null
    return when (type.definition) {
        OneValueDefinition.id -> {
            VariableHolds.One(typeOfValue(type.arguments.single()), resource.at(path.field(OneValue<*>::default.name)))
        }

        FieldsDefinition.id -> {
            VariableHolds.Things(thingFields(resource, held, path.field(Fields::fields.name)))
        }

        else -> {
            null
        }
    }
}

private fun ResourceId.at(path: ValuePath) = ValueLocation(resource = this, path = path)

private fun ValueReads.typeOfValue(written: TypeUse): TypeUse = readType(catalog.expand(written))

/** The fields [held] lists at [list]. One without a name or a type is no field yet. */
private fun ValueReads.thingFields(
    resource: ResourceId,
    held: DataValue,
    list: ValuePath,
): List<ThingField> {
    val items = held.fieldAt(Fields::fields.name) as? DataValue.ListValueWrapper
    return items?.value?.items.orEmpty().mapNotNull { item ->
        val type = (item.value as? DataValue.NamedWrapper)?.value?.actualType?.takeIf { it.definition == FieldOfDefinition.id }
        val name = (item.value.fieldAt(HeldField::name.name) as? DataValue.StringValueWrapper)?.value?.takeIf { it.isNotBlank() }
        if (type == null || name == null) return@mapNotNull null
        val default = resource.at(list.item(item.id).field(FieldOf<*>::default.name))
        ThingField(item.id.value, name, typeOfValue(type.arguments.single()), default)
    }
}

private fun DataValue.fieldAt(name: String): DataValue? =
    (unwrapNamed() as? DataValue.RecordWrapper)
        ?.value
        ?.fields
        ?.firstOrNull { it.name == name }
        ?.value
        ?.unwrapNamed()

/** The type of the things of the variable [resource], which its name means where a type is written. */
fun thingType(resource: ResourceId): TypeUse = ThingDefinition.id.use(listOf(TypeDefinitionId.derived(resource, THING_KEYS).use()))

/** The variable a value of [type] is a thing of, or null when it is none. */
fun variableOfThing(type: TypeUse): ResourceId? =
    type
        .takeIf { it.isThing }
        ?.named
        ?.arguments
        ?.singleOrNull()
        ?.named
        ?.definition
        ?.contentOwner()

/**
 * The variable of every thing this type or a part of it stands for, also one that holds no fields any longer. Null is a
 * thing of no variable, which nothing can be.
 */
fun TypeUse.variablesOfThings(): Set<ResourceId?> =
    when (this) {
        is TypeUse.NullableWrapper -> {
            value.value.variablesOfThings()
        }

        is TypeUse.NamedWrapper -> {
            if (isThing) {
                setOf(variableOfThing(this))
            } else {
                value.arguments.flatMapTo(linkedSetOf()) {
                    it.variablesOfThings()
                }
            }
        }

        else -> {
            emptySet()
        }
    }

private val TypeUse.isThing: Boolean get() = named?.definition == ThingDefinition.id

/** Whether the variable [resource] holds fields, so that its name is a type. */
context(reads: QueryReads<ValueSource>)
fun holdsFields(resource: ResourceId): Boolean = reads.read(HoldsOf(resource)) is VariableHolds.Things

/** The record of every field of a thing of the variable [resource] by name, as a rule and an event read them together. */
fun fieldsType(resource: ResourceId): TypeUse = TypeDefinitionId.derived(resource, HELD).use()

private const val HELD = "T"

/** What one stored row of the variable [resource] is while that holds one value: a record of its keys and the value. */
internal fun rowType(resource: ResourceId): TypeUse = TypeDefinitionId.derived(resource, VARIABLE_ROW).use()

/** The type parameter of a variable that tells its things from those of any other. */
private const val THING_KEYS = "K"

/** The keys of the variable [id] in the order a call gives them, or none when everyone shares its value. */
internal fun ValueReads.variableKeys(id: com.typewritermc.types.ResourceId): List<VariableKey> {
    val path = storedExport(id.toSkir())?.keys ?: return emptyList()
    val list = value(ValueLocation(resource = id.toSkir(), path = path)) as? Availability.Available
    val listed = list?.value.parameters()
    return listed.map { VariableKey(it.id, if (listed.size == 1) ONLY_KEY else it.id, it.name, it.type) }
}

/** Whether the variable [resource] keeps something for each of its keys, and not one value for everyone. */
fun ValueReads.hasKeys(resource: ResourceId): Boolean = variableKeys(resource.toResourceId()).isNotEmpty()

/** The key Typewriter fills in when a thing of the variable [id] is made, or null when its other keys alone say which one it is. */
internal fun ValueReads.madeBy(id: com.typewritermc.types.ResourceId): VariableKey? = variableKeys(id).firstOrNull { it.type == ID }

/** The key whose name is the thing itself in an override of the variable [id], which [holds] this. Null is none. */
internal fun ValueReads.namesItself(
    id: ResourceId,
    holds: VariableHolds?,
): VariableKey? = if (holds is VariableHolds.Things) madeBy(id.toResourceId()) else null

private val ID = IdDefinition.id.use()

/** The row [inputs], by the name of each key, mean of the variable [id]. Prediction and every formula find a row by this. */
internal fun ValueReads.variablePlace(
    id: com.typewritermc.types.ResourceId,
    inputs: Map<String, Any?>,
    environment: SourceEvaluationEnvironment,
): Place =
    rowOf(
        id,
        variableKeys(id).associate { key -> key.role to keyValue(key, inputs[key.name], environment) } + useKey(id, environment.path),
    )

/** Where the rows of the variable [id] are that have [given] as their keys, which may leave some out. */
internal fun ValueReads.variableRows(
    id: com.typewritermc.types.ResourceId,
    given: Map<String, Any?>,
    environment: SourceEvaluationEnvironment,
): Place =
    rowOf(
        id,
        variableKeys(id).filter { it.name in given }.associate { key -> key.role to keyValue(key, given[key.name], environment) } +
            useKey(id, environment.path),
    )

/** Which use the variable [id] is of where [path] runs, as a key that its rows have beside its own. */
private fun ValueReads.useKey(
    id: com.typewritermc.types.ResourceId,
    path: InstancePath,
): Keys = keysOfCopy(InstancePath(copies?.pathOf(id.toSkir(), path.segments).orEmpty()))

/** The key that the rows of the copy of a variable at [path] have beside its own. */
internal fun ValueReads.keysOfCopy(path: InstancePath): Keys = keysOfUse(InstancePath(copies?.savedPath(path.segments) ?: path.segments))

/** The path of the copy of the variable [id] whose rows say [saved], or that itself when there is none any more. */
internal fun ValueReads.copyOf(
    id: com.typewritermc.types.ResourceId,
    saved: InstancePath,
): InstancePath = copies?.copySavedAs(id.toSkir(), saved.segments)?.let(::InstancePath) ?: saved

/** The key that says which use the variable [id] is of to whoever is outside its reusable book, or null when it is in none. */
internal fun ValueReads.useKeyOf(id: com.typewritermc.types.ResourceId): VariableKey? =
    useOf(id.toSkir())?.let { VariableKey(OF_USE, OF_USE, it.name, usedBookType(it.book)) }

/** The path of the copy of its variable that this thing is of, which is empty for one in no reusable book. */
internal val Thing<*>.usePath: InstancePath
    get() = usePathOf((keys.firstOrNull { it.called == OF_USE } as? PlainKey)?.let { DataValue.serializer.fromJsonCode(it.value) })

/** What every row of the variable [id] in the copy that is meant at [path] calls its keys. One with other keys is from before those changed. */
internal fun ValueReads.rolesOf(
    id: com.typewritermc.types.ResourceId,
    path: InstancePath,
): Set<String> = variableKeys(id).mapTo(linkedSetOf()) { it.role } + useKey(id, path).keys

private fun ValueReads.rowOf(
    id: com.typewritermc.types.ResourceId,
    keys: Keys,
): Place = Place(variableRows(id), keys, ValuePath.root)

/** What the rows of the variable [id] are declared as. */
fun ValueReads.variableRows(id: com.typewritermc.types.ResourceId): Declaration.Content =
    Declaration.Content(id, checkNotNull(storedExport(id.toSkir())) { "Only a variable has rows" }.holds)

/** [given], what a formula gave as [key], as the rows hold it. */
internal fun ValueReads.keyValue(
    key: VariableKey,
    given: Any?,
    environment: SourceEvaluationEnvironment,
): KeyValue {
    val type = (catalog.resolve(key.type) as Resolution.Ready).value

    @Suppress("UNCHECKED_CAST")
    val binding = bindings.bind(type) as NativeBinding<Any>
    val value = binding.fromValueAny(requireNotNull(given) { "Missing variable key ${key.name}" }, environment)
    if (value is Identity || value is Set<*>) return Owner.of(value)
    val complete = type.complete(binding.encode(checkNotNull(value))) as? CompletenessResult.Complete
    val stored = requireNotNull(complete) { "The key ${key.name} is incomplete" }.value.value
    KeyValue.Plain.problem(stored)?.let(environment::fail)
    return KeyValue.Plain(stored)
}

/** The thing whose fields are in this row of a variable. */
internal fun Place.thing(): Thing<Any?> {
    val variable = (declaration as Declaration.Content).resource
    return Thing(variable, keys.toSortedMap().map { (role, key) -> key.inThing(role) })
}

private fun KeyValue.inThing(role: String): ThingKey =
    when (this) {
        is Owner.One -> OwningKey(role, identity)
        is Owner.Group -> error("Several identities together say which row this is, so there is no thing of it")
        is KeyValue.Plain -> PlainKey(role, DataValue.serializer.toJsonCode(value))
    }

/** The row that holds the fields of [thing]. */
internal fun ValueReads.rowOf(thing: Thing<*>): Place =
    rowOf(
        thing.variable,
        thing.keys.associate { key ->
            when (key) {
                is OwningKey -> key.called to Owner.One(key.owner)
                is PlainKey -> key.called to KeyValue.Plain(DataValue.serializer.fromJsonCode(key.value))
                else -> error("Unknown thing key $key")
            }
        },
    )

/** What [thing] has as the key [key], as a formula reads it. */
internal fun ValueReads.keyOf(
    thing: Thing<*>,
    key: VariableKey,
    environment: SourceEvaluationEnvironment,
): Any? =
    when (val held = thing.keys.firstOrNull { it.called == key.role }) {
        is OwningKey -> {
            environment.binding(key.type).toValueAny(held.owner, environment)
        }

        is PlainKey -> {
            val at = ValueLocation(resource = thing.variable.toSkir(), path = ValuePath.root)
            DataValue.serializer.fromJsonCode(held.value).toFormulaValue(key.type, at, catalog)
        }

        else -> {
            environment.fail("This was made before it had the key ${key.name}")
        }
    }

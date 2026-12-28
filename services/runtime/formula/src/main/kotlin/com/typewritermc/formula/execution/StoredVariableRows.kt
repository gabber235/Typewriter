package com.typewritermc.formula.execution

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.descendants
import com.typewritermc.formula.eval.FieldBinding
import com.typewritermc.formula.eval.VariableBinding
import com.typewritermc.formula.eval.VariableRows
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.toFormulaValue
import com.typewritermc.identity.Id
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Thing
import com.typewritermc.identity.restsOn
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Settable
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.ThingTransaction
import com.typewritermc.stored.isThing
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.ResourceId
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.toSkir
import com.typewritermc.types.toValueAny
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeUse

/**
 * The rows of the variables of [values] while changes run in [tx], where the values the changes were captured with are
 * [locals]. The published content stays as [environment] reads it, and [now] reads every variable as changed so far.
 */
internal class StoredVariableRows(
    private val values: ExecutionValues,
    private val tx: ThingTransaction,
    private val reads: QueryReads<ValueSource>,
    private val environment: SourceEvaluationEnvironment,
    private val locals: Map<String, Any?>,
    var now: SourceEvaluationEnvironment,
) : VariableRows {
    private val codec = StoredCodec(values.catalog, values.bindings)

    override fun row(
        variable: ResourceId,
        keys: Map<String, Any?>,
    ): VariableBinding? {
        val holds = reads.read(HoldsOf(variable.toSkir())) as? VariableHolds.One ?: return null
        val place = values.variablePlace(variable, locals + keys, environment)
        requireKeys(place)
        val binding = binding(holds.type)
        return VariableBinding(
            address(place),
            toFormula = { binding.toValueAny(it, now) },
            toNative = { requireNotNull(native(holds.type, it)) },
        ) { now.exported(variable, keys) }
    }

    override fun field(
        variable: ResourceId,
        thing: Any,
        name: String,
    ): FieldBinding? {
        val field = environment.field(variable, name) ?: return null
        val held = environment.thing(variable, thing)
        requireThere(held)
        return FieldBinding(
            address(values.rowOf(held)),
            field.id,
            toFormula = { it.toFormulaValue(field.type, field.default, values.catalog) },
            toStored = { stored(field.type, it) },
        ) { now.default(field) }
    }

    override fun make(
        variable: ResourceId,
        keys: Map<String, Any?>,
        fields: Map<String, Any?>,
        origin: String,
    ): Any? {
        val id = checkNotNull(values.madeBy(variable)) { "The checker allows making only a thing with an Id." }
        val made = binding(id.type).toValueAny(Id(tx.nextId(origin)), now)
        val place = values.variablePlace(variable, keys + (id.name to made), now)
        requireKeys(place)
        val row =
            fields.entries.associate { (name, value) ->
                val field = checkNotNull(environment.field(variable, name)) { "The checker found the field $name." }
                field.id to stored(field.type, value)
            }
        // One without any field written is there all the same.
        tx.set(address(place), StoredFields(row))
        return now.thingValue(place)
    }

    override fun drop(
        variable: ResourceId,
        thing: Any,
    ) {
        val held = environment.thing(variable, thing)
        requireThere(held)
        tx.end(held, values.rowOf(held))
    }

    @OptIn(GeneratedSdkApi::class)
    private fun address(place: Place): Settable<Any> = Settable(place) { place.keys }

    @Suppress("UNCHECKED_CAST")
    private fun binding(type: TypeUse) = environment.binding(type) as NativeBinding<Any>

    /** [value] as Kotlin holds it, once everything it points to is known to be there. */
    private fun native(
        type: TypeUse,
        value: Any?,
    ): Any? {
        val binding = binding(type)
        val given = binding.fromValueAny(now.force(value), now) ?: return null
        if (type !is TypeUse.ScalarWrapper) {
            for (part in binding.encode(given).descendants()) if (part.value.isThing) requireThere(codec.identity(part.value))
        }
        return given
    }

    private fun stored(
        type: TypeUse,
        value: Any?,
    ): DataValue = native(type, value)?.let(binding(type)::encode) ?: DataValue.NULL

    private fun requireKeys(place: Place) =
        place.keys.values
            .filterIsInstance<Owner.One>()
            .forEach { requireThere(it.identity) }

    /** Refuses everything when [identity], or something it rests on, was made once and is dropped by now. */
    private fun requireThere(identity: Identity) {
        for (thing in identity.restsOn + identity) {
            if (thing !is Thing<*> || values.madeBy(thing.variable) == null) continue
            if (tx.read(address(values.rowOf(thing))) == null) now.dropped(thing.variable)
        }
    }
}

package com.typewritermc.types

import com.typewritermc.authoring.Assignment
import com.typewritermc.authoring.BoundPath
import com.typewritermc.authoring.CompleteValue
import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.Patch
import com.typewritermc.authoring.Position
import com.typewritermc.authoring.boundPath
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.computedParts
import com.typewritermc.authoring.of
import com.typewritermc.formula.NamedValue
import com.typewritermc.formula.RecordValue
import com.typewritermc.formula.Var
import com.typewritermc.formula.formulaForm
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.catalog.isNominalSubtype
import skirout.editor.v1.diagnostic.Diagnostic
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.FloatWidth
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.MapRow
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.NativeBindingId
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.typed_value.PortableValue
import java.math.BigDecimal
import java.math.BigInteger

interface NativeBinding<T> {
    val provider: NativeBindingId
    val signature: String
    val actualType: TypeUse
    val nativeClass: kotlin.reflect.KClass<*>? get() = null
    val opaque: Boolean get() = false

    fun encode(value: T): DataValue

    fun decode(value: CompleteValue): T

    /** The Kotlin value of an evaluation value, with no DataValue between. Reads a nested value only to convert it, through [values]. */
    fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): T

    /** The evaluation value of a Kotlin value, in the catalog's representation: the form the stored value walk gives. */
    fun toValue(
        value: T,
        values: EvaluationValues,
    ): Any?
}

/**
 * What a conversion between evaluation values and Kotlin needs from the evaluation that runs it. A formula function
 * call is one, so a provider's values cross at its own edge.
 */
interface EvaluationValues {
    /** A value not yet evaluated, evaluated one level; any other value as it is. */
    fun resolve(value: Any?): Any?

    /** [value] with everything inside it evaluated. */
    fun force(value: Any?): Any?

    /** Stops the current call with [message], as a failure the provider caused. */
    fun fail(message: String): Nothing
}

interface NativeBindingRegistry {
    fun bind(actual: CheckedType): NativeBinding<*>

    /**
     * The stored fields of [value], a code record of a resource whose type is still [type], such as one whose computed
     * argument its own content gives once saved: each known field through its own binding, and each field that waits on
     * an open argument unfilled, as a partial record holds it. A waiting field's Kotlin value is not read.
     */
    fun encodePartial(
        type: ResourceType.Partial,
        value: Any,
    ): Map<String, DataValue>

    /** Returns null only when no initializer is declared. An explicit null has a portable representation. */
    fun initialize(
        owner: FieldOwner,
        type: TypeUse,
    ): DataValue?

    fun decode(
        value: CompleteValue,
        expected: TypeTemplate,
    ): Any? = bind(value.schema).decode(value)

    /** The same bindings over [catalog], such as a view's catalog with its content types. */
    fun over(catalog: CheckedCatalog): NativeBindingRegistry

    /**
     * A code record of [actual] from the evaluation values a formula gave, each converted through its field's binding.
     * A field left out takes its catalog default. A default that only the Kotlin constructor has does not count.
     * Init checks run either way, and what they throw reaches the caller. The answer is the instance's evaluation value.
     */
    fun construct(
        actual: CheckedType,
        fields: Map<String, Any?>,
        values: EvaluationValues,
    ): Any?
}

class NativeBindingException(
    val code: String,
    message: String,
) : IllegalArgumentException(message)

sealed interface NativeValidationResult {
    data object Valid : NativeValidationResult

    data class Rejected(
        val findings: List<Diagnostic>,
    ) : NativeValidationResult
}

/**
 * Owns native bindings for one checked catalog, combining generated factories with framework representations.
 *
 * Bindings are cached by concrete type and reject checked types from another generation. Deferred bindings allow
 * recursive record factories to refer to themselves during construction, but fail if used before initialization.
 * Nullable and container child bindings resolve only when a value or signature needs them.
 * Concrete definitions without a native factory retain [PortableValue] content; open records dispatch through
 * the actual authored type. Native sets and maps reject duplicates that their Kotlin containers would discard.
 */
class FactoryNativeBindingRegistry(
    private val catalog: CheckedCatalog,
    private val factories: List<NativeBindingFactory>,
    private val initializers: Map<FieldOwner, () -> Any?> = emptyMap(),
) : NativeBindingRegistry {
    private val factoriesByDefinition = factories.groupBy(NativeBindingFactory::definition)
    private val bindings = mutableMapOf<TypeUse, DeferredNativeBinding>()

    override fun over(catalog: CheckedCatalog): NativeBindingRegistry = FactoryNativeBindingRegistry(catalog, factories, initializers)

    override fun bind(actual: CheckedType): NativeBinding<*> {
        if (actual.catalog != catalog.generation) {
            throw NativeBindingException(
                "catalog_generation_mismatch",
                "The checked type belongs to catalog ${actual.catalog.value}, but this registry belongs to ${catalog.generation.value}.",
            )
        }
        return synchronized(bindings) {
            bindings[actual.use] ?: DeferredNativeBinding(actual).also { deferred ->
                bindings[actual.use] = deferred
                try {
                    deferred.initialize(createBinding(actual))
                } catch (failure: Throwable) {
                    bindings.remove(actual.use, deferred)
                    throw failure
                }
            }
        }
    }

    override fun encodePartial(
        type: ResourceType.Partial,
        value: Any,
    ): Map<String, DataValue> {
        val factory =
            factoriesByDefinition[type.definition]?.singleOrNull()
                ?: throw NativeBindingException(
                    "no_partial_native_fields",
                    "${type.definition} has no generated fields to encode a partial value from.",
                )
        val known =
            type.schema.knownFields.associate { field ->
                @Suppress("UNCHECKED_CAST")
                val binding = bind(resolve(field.type)) as NativeBinding<Any?>
                field.key to binding.encode(factory.readField(value, field.key))
            }
        return known + type.schema.dependentFields.associate { it.owner.name to DataValue.UNFILLED }
    }

    override fun initialize(
        owner: FieldOwner,
        type: TypeUse,
    ): DataValue? {
        val create = initializers[owner] ?: return null
        val checked = resolve(type)
        val encoded = bind(checked).encodeGenerated(create())
        require(checked.complete(encoded) is CompletenessResult.Complete) { "Incomplete initializer for $owner." }
        return encoded
    }

    override fun decode(
        value: CompleteValue,
        expected: TypeTemplate,
    ): Any? {
        val expectedUse = expected.concreteFor(value.schema.use)
        if (expectedUse == value.schema.use) return bind(value.schema).decode(value)
        val checked = resolve(expectedUse)
        val authored = value.value
        val portable = if (authored is DataValue.NamedWrapper) authored.payload else authored
        val complete =
            when (val result = checked.complete(portable)) {
                is CompletenessResult.Complete -> {
                    result.value
                }

                is CompletenessResult.Unfinished -> {
                    throw NativeBindingException("unfinished_native_projection", result.locations.joinToString())
                }

                is CompletenessResult.Invalid -> {
                    throw NativeBindingException("invalid_native_projection", result.problems.joinToString())
                }
            }
        return bind(checked).decode(complete)
    }

    override fun construct(
        actual: CheckedType,
        fields: Map<String, Any?>,
        values: EvaluationValues,
    ): Any? {
        requireCurrentCatalog(actual)
        val binding = bind(actual)
        val completed =
            actual.schema.fields.associate { field ->
                val value =
                    if (field.key in fields) {
                        fields[field.key]
                    } else {
                        val fallback = field.fallback ?: values.fail("Missing required field ${field.key}.")
                        val type = resolve(field.type)
                        val result = type.complete(fallback.value)
                        if (result !is CompletenessResult.Complete) values.fail("Invalid fallback for ${field.key}.")
                        val codec = bind(type)
                        codec.toValueAny(codec.decode(result.value), values)
                    }
                field.key to value
            }
        val record = RecordValue(actual.use, completed)
        return binding.toValueAny(binding.fromValueAny(record, values), values)
    }

    private fun requireCurrentCatalog(actual: CheckedType) {
        if (actual.catalog != catalog.generation) {
            throw NativeBindingException(
                "catalog_generation_mismatch",
                "The checked type belongs to catalog ${actual.catalog.value}, but this registry belongs to ${catalog.generation.value}.",
            )
        }
    }

    private fun binding(actual: CheckedType): NativeBinding<*> = bind(actual)

    private fun createBinding(actual: CheckedType): NativeBinding<*> =
        when (val use = actual.use) {
            is TypeUse.ScalarWrapper -> {
                ScalarNativeBinding(actual, use)
            }

            is TypeUse.NullableWrapper -> {
                NullableNativeBinding(actual, use) { binding(resolve(use.value.value)) }
            }

            is TypeUse.NamedWrapper -> {
                patchBinding(actual, use.value) ?: varBinding(actual, use.value) ?: varValueBinding(actual, use.value)
                    ?: rangeBinding(actual, use.value)
                    ?: boundPathBinding(actual, use.value)
                    ?: collectionBinding(actual, use.value)
                    ?: namedBinding(actual, use.value)
            }

            // A function value is its stored body: the Formula record's binding reads and writes it.
            is TypeUse.FunctionWrapper -> {
                binding(resolve(use.storedUse))
            }

            else -> {
                unknownVariant(use)
            }
        }

    /**
     * A named type's generated binding. Without a factory, a record that is never constructed itself binds through its
     * cases' own bindings, unless it is an enum whose cases have no Kotlin class (a content or canonical enum), which
     * crosses as a portable value. A Kotlin sealed type made only of objects is enum shaped too, but each object case
     * has its own factory, so it binds polymorphically.
     */
    private fun namedBinding(
        actual: CheckedType,
        use: NamedTypeUse,
    ): NativeBinding<*> {
        val candidates = factoriesByDefinition[use.definition].orEmpty()
        if (candidates.isEmpty()) {
            val representation = actual.schema.representation
            val classlessEnum =
                actual.enumCases() != null &&
                    representation.closedCases().orEmpty().none { case -> case.definition in factoriesByDefinition }
            return if (representation is ResolvedRepresentation.RecordWrapper && !representation.isInstantiable() && !classlessEnum) {
                PolymorphicNativeBinding(actual, use, catalog, this)
            } else {
                PortableNativeBinding(actual, use, this)
            }
        }
        require(candidates.size == 1) { "Expected one native binding factory for ${use.definition}, found ${candidates.size}." }
        return FactoryCheckedNativeBinding(actual, candidates.single().bind(actual, appliedArguments(use)))
    }

    private fun patchBinding(
        actual: CheckedType,
        use: NamedTypeUse,
    ): NativeBinding<*>? {
        if (use.definition != StandardTypes.Patch.id) return null
        return PatchNativeBinding(use, actual, { binding(resolve(it)) }, ::wholeContribution)
    }

    /** Assigning an entire native record supplies every one of its fields, including nulls. */
    private fun wholeContribution(
        target: NamedTypeUse,
        value: Any,
    ): Patch<*> {
        val factory = requireNotNull(factoriesByDefinition[target.definition]?.singleOrNull())
        val fields =
            resolve(target.use).schema.fields.associate { field ->
                field.key to Assignment.Value(factory.readField(value, field.key))
            }
        return Patch<Any?>(target, fields)
    }

    /**
     * Var is an interface with no generated binding: stored data reads and writes it by each value's own case, and an
     * evaluation value crosses as a Var.Value of its value type.
     */
    private fun varBinding(
        actual: CheckedType,
        use: NamedTypeUse,
    ): NativeBinding<*>? {
        if (use.definition != VAR_DEFINITION) return null
        val value = use.arguments.firstOrNull() ?: return null
        return VarNativeBinding(actual, PolymorphicNativeBinding(actual, use, catalog, this), value) { binding(resolve(value)) }
    }

    /** The plain case of a Var, whose stored data may hold formulas where its Kotlin class has no place for them. */
    private fun varValueBinding(
        actual: CheckedType,
        use: NamedTypeUse,
    ): NativeBinding<*>? = if (use.definition == VAR_VALUE) VarValueNativeBinding(actual, namedBinding(actual, use), catalog) else null

    /** IntRange is Kotlin's own class, with no generated binding: it crosses as an IntRange wherever it appears. */
    private fun rangeBinding(
        actual: CheckedType,
        use: NamedTypeUse,
    ): NativeBinding<*>? {
        if (use.definition != StandardTypes.intRange) return null
        return IntRangeNativeBinding(use, actual) { binding(resolve(integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use)) }
    }

    /** The SDK's own class again: its type argument is what the field takes, so the value needs only the location. */
    private fun boundPathBinding(
        actual: CheckedType,
        use: NamedTypeUse,
    ): NativeBinding<*>? = if (use.definition == StandardTypes.BoundPath.id) BoundPathNativeBinding(use, actual) else null

    private fun appliedArguments(use: NamedTypeUse): com.typewritermc.authoring.AppliedNativeArguments =
        com.typewritermc.authoring.AppliedNativeArguments(
            use.arguments,
            use.arguments.map { binding(resolve(it)) },
            NativeBindingResolver { binding(resolve(it)) },
        )

    internal fun resolve(use: TypeUse): CheckedType =
        when (val result = catalog.resolve(use)) {
            is Resolution.Ready -> result.value
            is Resolution.Invalid -> throw NativeBindingException("unresolved_native_argument", result.diagnostics.joinToString())
        }

    private fun collectionBinding(
        actual: CheckedType,
        use: NamedTypeUse,
    ): NativeBinding<*>? =
        when (val representation = actual.schema.representation) {
            is ResolvedRepresentation.SequenceWrapper -> {
                when (representation.value.kind) {
                    CollectionKind.LIST -> ListNativeBinding(use, actual) { binding(resolve(representation.value.item)) }
                    CollectionKind.SET -> SetNativeBinding(use, actual) { binding(resolve(representation.value.item)) }
                    else -> unknownVariant(representation.value.kind)
                }
            }

            is ResolvedRepresentation.MappingWrapper -> {
                MapNativeBinding(
                    use,
                    actual,
                    resolveKey = { binding(resolve(representation.value.key)) },
                    resolveValue = { binding(resolve(representation.value.value)) },
                )
            }

            is ResolvedRepresentation.LinkWrapper -> {
                LinkNativeBinding(use, actual, representation.value.endpoint)
            }

            else -> {
                null
            }
        }
}

private fun TypeTemplate.concreteFor(actual: TypeUse): TypeUse =
    when (this) {
        is TypeTemplate.ParameterWrapper -> {
            actual
        }

        is TypeTemplate.ScalarWrapper -> {
            value.use
        }

        is TypeTemplate.NullableWrapper -> {
            if (actual is TypeUse.NullableWrapper) {
                value.value.concreteFor(actual.value.value).nullable()
            } else {
                value.value.concreteFor(actual).nullable()
            }
        }

        is TypeTemplate.NamedWrapper -> {
            val named = actual as? TypeUse.NamedWrapper
            if (named?.value?.definition == value.definition && named.value.arguments.size == value.arguments.size) {
                value.definition.use(
                    value.arguments.zip(named.value.arguments).map { (template, argument) ->
                        template.concreteFor(argument)
                    },
                )
            } else {
                actual
            }
        }

        is TypeTemplate.FunctionWrapper -> {
            val function = actual.function
            if (function != null && function.parts.size == value.parts.size) {
                TypeUse.FunctionWrapper(
                    function.copy(
                        context =
                            value.context.zip(
                                function.context,
                            ) { template, slot -> slot.copy(type = template.type.concreteFor(slot.type)) },
                        parameters =
                            value.parameters.zip(
                                function.parameters,
                            ) { template, slot -> slot.copy(type = template.type.concreteFor(slot.type)) },
                        result = value.result.concreteFor(function.result),
                    ),
                )
            } else {
                actual
            }
        }

        else -> {
            unknownVariant(this)
        }
    }

private class DeferredNativeBinding(
    override val checked: CheckedType,
) : NativeBinding<Any?>,
    GeneratedCheckedNativeBinding,
    AuthoredNativeBinding {
    private var delegate: NativeBinding<*>? = null

    override val provider: NativeBindingId
        get() = requireDelegate().provider
    override val signature: String
        get() = delegate?.signature ?: checked.use.canonicalText
    override val actualType: TypeUse
        get() = checked.use
    override val nativeClass: kotlin.reflect.KClass<*>?
        get() = delegate?.nativeClass
    override val opaque: Boolean
        get() = delegate?.opaque ?: false

    fun initialize(binding: NativeBinding<*>) {
        check(delegate == null) { "A native binding can only be initialized once." }
        delegate = binding
    }

    override fun encode(value: Any?): DataValue = requireDelegate().encodeAny(value)

    override fun decode(value: CompleteValue): Any? = requireDelegate().decodeAny(value)

    override fun decodeAuthored(value: DataValue): Any? = requireDelegate().decodeAuthoredAny(value)

    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): Any? = requireDelegate().fromValueAny(value, values)

    override fun toValue(
        value: Any?,
        values: EvaluationValues,
    ): Any? = requireDelegate().toValueAny(value, values)

    private fun requireDelegate(): NativeBinding<*> =
        delegate
            ?: throw NativeBindingException(
                "recursive_native_binding_initialization",
                "A recursive native binding was used before initialization completed.",
            )
}

private val FRAMEWORK_NATIVE_BINDING = NativeBindingId(value = "typewriter.framework")

/**
 * A type with no Kotlin class, such as a content type. Stored data decodes to a [PortableValue]; an evaluation value
 * stays its forced RecordValue or NamedValue in a Kotlin slot, and comes back as it went. Either form is stored and
 * evaluated alike, so what a formula built can be kept, and what was kept can be read by a formula.
 */
private class PortableNativeBinding(
    override val checked: CheckedType,
    private val application: NamedTypeUse,
    private val registry: FactoryNativeBindingRegistry,
) : NativeBinding<Any>,
    GeneratedCheckedNativeBinding {
    override val actualType: TypeUse = application.use
    override val provider: NativeBindingId = NativeBindingId(value = "typewriter.portable")
    override val signature: String = "portable(${actualType.canonicalText})"
    override val opaque: Boolean = true

    /** Encodes [value] as its own actual type, which is this binding's type or, for a closed union, one of its cases. */
    override fun encode(value: Any): DataValue {
        val type =
            value.classlessType() ?: throw NativeBindingException(
                "wrong_portable_value",
                "Only a value without a Kotlin class encodes through a portable binding.",
            )
        val actual = type.named
        if (type != actualType && (actual == null || !checked.isNominalSubtype(actual.definition, application.definition))) {
            throw NativeBindingException("wrong_portable_actual_type", "The portable value type does not match its native binding.")
        }
        val payload =
            when (value) {
                is RecordValue -> {
                    DataValue.record(
                        fields(type) { name, field -> field.encodeAny(field.fromValueAny(value.fields[name], Evaluated)) },
                    )
                }

                is NamedValue -> {
                    DataValue.UNIT
                }

                else -> {
                    (value as PortableValue).payload
                }
            }
        return DataValue.named(actual ?: application, payload)
    }

    /** Each field of [type] by its name, as [convert] gives it through the field's own binding. */
    private fun <R> fields(
        type: TypeUse,
        convert: (String, NativeBinding<*>) -> R,
    ): Map<String, R> =
        registry
            .resolve(type)
            .schema.fields
            .associate { field -> field.key to convert(field.key, registry.bind(registry.resolve(field.type))) }

    private fun evaluated(
        stored: PortableValue,
        values: EvaluationValues,
    ): Any {
        val record = stored.payload as? DataValue.RecordWrapper ?: return NamedValue(stored.actualType, Unit)
        return RecordValue(
            stored.actualType,
            fields(stored.actualType) { name, field ->
                val held = record.field(name) ?: throw NativeBindingException("missing_native_field", "Missing native field $name.")
                field.toValueAny(field.decodeAny(complete(field, held)), values)
            },
        )
    }

    /** Decodes the stored value as the type it was written with, so a union value keeps its case. */
    override fun decode(value: CompleteValue): PortableValue =
        PortableValue(
            actualType = (value.value as? DataValue.NamedWrapper)?.value?.actualType?.use ?: actualType,
            payload = value.payload<DataValue>(),
        )

    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): Any =
        when (val forced = values.force(value)) {
            is RecordValue, is NamedValue -> forced
            else -> values.fail("Expected a value of ${actualType.canonicalText}, got $forced.")
        }

    override fun toValue(
        value: Any,
        values: EvaluationValues,
    ): Any? =
        when (value) {
            is RecordValue, is NamedValue -> value
            is PortableValue -> evaluated(value, values)
            else -> values.fail("A provider returned ${value::class.simpleName} where a ${actualType.canonicalText} was expected.")
        }
}

/** The type a value without a Kotlin class carries itself, or null for an instance of one. */
private fun Any.classlessType(): TypeUse? =
    when (this) {
        is RecordValue -> type
        is NamedValue -> type
        is PortableValue -> actualType
        else -> null
    }

/** The values inside one that is evaluated already. */
private object Evaluated : EvaluationValues {
    override fun resolve(value: Any?): Any? = value

    override fun force(value: Any?): Any? = value

    override fun fail(message: String): Nothing = throw NativeBindingException("wrong_native_value", message)
}

private class PolymorphicNativeBinding(
    override val checked: CheckedType,
    private val application: NamedTypeUse,
    private val catalog: CheckedCatalog,
    private val registry: FactoryNativeBindingRegistry,
) : NativeBinding<Any>,
    GeneratedCheckedNativeBinding,
    AuthoredNativeBinding {
    override val actualType: TypeUse = application.use
    override val provider: NativeBindingId = NativeBindingId(value = "typewriter.polymorphic")
    override val signature: String = "polymorphic(${actualType.canonicalText})"

    override fun encode(value: Any): DataValue = concreteBinding(value).encodeAny(value)

    override fun decode(value: CompleteValue): Any = decodeAuthored(value.value)

    /** Binds by the value's own type, which a RecordValue and a NamedValue carry. */
    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): Any {
        val actual =
            when (val resolved = values.resolve(value)) {
                is RecordValue -> resolved.type
                is NamedValue -> resolved.type
                else -> values.fail("Expected a value of ${actualType.canonicalText}, got $resolved.")
            }
        if (!catalog.isReadableAs(actual, actualType)) values.fail("A ${actual.canonicalText} is not a ${actualType.canonicalText}.")
        val concrete =
            when (val resolution = catalog.resolve(actual)) {
                is Resolution.Ready -> resolution.value
                is Resolution.Invalid -> values.fail("The type ${actual.canonicalText} is not available.")
            }
        return registry.bind(concrete).fromValueAny(value, values) as Any
    }

    /** Binds as encode does: by the instance's class, or by the type a value without one carries. */
    override fun toValue(
        value: Any,
        values: EvaluationValues,
    ): Any? = concreteBinding(value).toValueAny(value, values)

    /** Looked up once, since finding them goes through every type of the catalog. */
    private val concreteBindings by lazy { catalog.concreteForms(checked).map(registry::bind) }

    private fun concreteBinding(value: Any): NativeBinding<*> {
        value.classlessType()?.let { return registry.bind(registry.resolve(it)) }
        val candidates = concreteBindings.filter { binding -> binding.nativeClass?.isInstance(value) == true }
        if (candidates.size != 1) {
            throw NativeBindingException(
                "ambiguous_polymorphic_native_type",
                "Expected one concrete native binding for ${value::class.qualifiedName}, found ${candidates.size}.",
            )
        }
        return candidates.single()
    }

    override fun decodeAuthored(value: DataValue): Any {
        val named =
            value as? DataValue.NamedWrapper
                ?: throw NativeBindingException("missing_polymorphic_type_tag", "A polymorphic value requires its concrete named type.")
        if (!catalog.isReadableAs(named.actualType.use, actualType)) {
            throw NativeBindingException("unreadable_polymorphic_type", "The concrete value is not readable as its declared type.")
        }
        val concrete =
            when (val resolution = catalog.resolve(named.actualType.use)) {
                is Resolution.Ready -> {
                    resolution.value
                }

                is Resolution.Invalid -> {
                    throw NativeBindingException("unresolved_polymorphic_type", resolution.diagnostics.joinToString())
                }
            }
        val complete =
            when (val result = concrete.complete(named)) {
                is CompletenessResult.Complete -> {
                    result.value
                }

                is CompletenessResult.Unfinished -> {
                    throw NativeBindingException("unfinished_polymorphic_value", result.locations.joinToString())
                }

                is CompletenessResult.Invalid -> {
                    throw NativeBindingException("invalid_polymorphic_value", result.problems.joinToString())
                }
            }
        return registry.bind(concrete).decodeAny(complete) as Any
    }
}

private typealias CheckedNativeBinding = GeneratedCheckedNativeBinding

private class FactoryCheckedNativeBinding(
    override val checked: CheckedType,
    private val delegate: NativeBinding<*>,
) : NativeBinding<Any?>,
    CheckedNativeBinding {
    override val provider: NativeBindingId get() = delegate.provider
    override val signature: String get() = delegate.signature
    override val actualType: TypeUse get() = delegate.actualType
    override val nativeClass: kotlin.reflect.KClass<*>? get() = delegate.nativeClass
    override val opaque: Boolean get() = delegate.opaque

    override fun encode(value: Any?): DataValue = delegate.encodeAny(value)

    override fun decode(value: CompleteValue): Any? = delegate.decodeAny(value)

    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): Any? = delegate.fromValueAny(value, values)

    override fun toValue(
        value: Any?,
        values: EvaluationValues,
    ): Any? = delegate.toValueAny(value, values)
}

/**
 * A `Var<T, C>`: stored data through the polymorphic binding, by each value's own case. An evaluation value crosses as a
 * Var.Value of [value]'s Kotlin value; a function typed Var cannot cross in this layer, since its engine form is not
 * settled, and a Var.Computed coming back is a formula where a value was expected.
 */
private class VarNativeBinding(
    override val checked: CheckedType,
    private val stored: PolymorphicNativeBinding,
    private val value: TypeUse,
    resolveValue: () -> NativeBinding<*>,
) : NativeBinding<Any>,
    CheckedNativeBinding,
    AuthoredNativeBinding {
    private val valueBinding by lazy(LazyThreadSafetyMode.SYNCHRONIZED, resolveValue)
    override val provider: NativeBindingId get() = stored.provider
    override val signature: String get() = "var(${checked.use.canonicalText})"
    override val actualType: TypeUse get() = checked.use

    override fun encode(value: Any): DataValue = if (value is Var.Mixed<*, *>) value.authored else stored.encode(value)

    override fun decode(value: CompleteValue): Any = stored.decode(value)

    override fun decodeAuthored(value: DataValue): Any = stored.decodeAuthored(value)

    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): Any {
        if (this.value is TypeUse.FunctionWrapper) values.fail("A function typed Var cannot reach a provider yet.")
        return Var.Value<Any?, Any?>(valueBinding.fromValueAny(values.resolve(value), values))
    }

    override fun toValue(
        value: Any,
        values: EvaluationValues,
    ): Any? =
        when (value) {
            is Var.Value<*, *> -> valueBinding.toValueAny(value.value, values)
            else -> values.fail("A provider returned a formula where a value was expected.")
        }
}

/** A `Var.Value` through [plain], its generated binding, or a `Var.Mixed` of the same stored data when a formula gives a part of it. */
private class VarValueNativeBinding(
    override val checked: CheckedType,
    private val plain: NativeBinding<*>,
    private val catalog: CheckedCatalog,
) : NativeBinding<Any?>,
    CheckedNativeBinding {
    override val provider: NativeBindingId get() = plain.provider
    override val signature: String get() = plain.signature
    override val actualType: TypeUse get() = plain.actualType
    override val nativeClass: kotlin.reflect.KClass<*>? get() = plain.nativeClass
    override val opaque: Boolean get() = plain.opaque

    override fun encode(value: Any?): DataValue = if (value is Var.Mixed<*, *>) value.authored else plain.encodeAny(value)

    override fun decode(value: CompleteValue): Any? {
        val parts = catalog.computedParts(Position(checked.use, value.value, ValueLocation.of(NATIVE_VALUE)))
        return if (parts.isEmpty()) plain.decodeAny(value) else Var.Mixed<Any?, Any?>(value.value)
    }

    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): Any? = plain.fromValueAny(value, values)

    override fun toValue(
        value: Any?,
        values: EvaluationValues,
    ): Any? = plain.toValueAny(value, values)
}

/**
 * The stored scalar of a Kotlin value, chosen by its class: the inverse of [scalarValue] for every scalar kind, so any
 * value [scalarValue] returns comes back as the stored value it was read from. A value of no scalar class fails.
 */
fun scalarData(value: Any?): DataValue =
    when (value) {
        null -> DataValue.NULL
        Unit -> DataValue.UNIT
        is Boolean -> DataValue.BooleanWrapper(value)
        is String -> DataValue.StringValueWrapper(value)
        is ByteArray -> DataValue.bytes(value)
        is kotlin.time.Instant -> DataValue.timestamp(value)
        is kotlin.time.Duration -> DataValue.duration(value)
        is Type -> DataValue.TypeUseWrapper(value.use)
        is ValueLocation -> DataValue.ValueLocationWrapper(value)
        else -> numberData(value) ?: throw IllegalArgumentException("${value::class.simpleName} is not a scalar.")
    }

/** The stored integer, float or decimal of a Kotlin number, or null for a value of no number class. */
private fun numberData(value: Any): DataValue? =
    when (value) {
        is Byte, is Short, is Int, is Long, is UByte, is UShort, is UInt, is ULong, is BigInteger -> {
            DataValue.integer(value.toBigInteger(IntegerWidth.SIGNED_SIXTY_FOUR))
        }

        is Float -> {
            DataValue.FloatWrapper(value.toDouble())
        }

        is Double -> {
            DataValue.FloatWrapper(value)
        }

        is BigDecimal -> {
            DataValue.DecimalWrapper(value.toPlainString())
        }

        else -> {
            null
        }
    }

/**
 * The Kotlin value of the stored scalar [this] of [kind], as its native binding decodes it: an integer at its declared
 * width, a float as Float or Double, a type as [Type]. A Float32 that would lose precision fails.
 */
fun DataValue.scalarValue(kind: ScalarKind): Any? =
    when (kind) {
        ScalarKind.UNIT -> {
            Unit
        }

        ScalarKind.BOOLEAN -> {
            (this as DataValue.BooleanWrapper).value
        }

        ScalarKind.TEXT -> {
            (this as DataValue.StringValueWrapper).value
        }

        ScalarKind.BYTES -> {
            (this as DataValue.BytesWrapper).value.toByteArray()
        }

        ScalarKind.TIMESTAMP -> {
            (this as DataValue.TimestampWrapper).instant
        }

        ScalarKind.DURATION -> {
            (this as DataValue.DurationWrapper).duration
        }

        ScalarKind.TYPE -> {
            Type((this as DataValue.TypeUseWrapper).value)
        }

        ScalarKind.VALUE_LOCATION -> {
            (this as DataValue.ValueLocationWrapper).value
        }

        else -> {
            numericValue(kind)
        }
    }

private fun DataValue.numericValue(kind: ScalarKind): Any =
    when (kind) {
        is ScalarKind.IntegerWrapper -> {
            (this as DataValue.IntegerWrapper).bigInteger.toNativeInteger(kind.value.width)
        }

        is ScalarKind.FloatWrapper -> {
            (this as DataValue.FloatWrapper).value.atWidth(kind.value.width)
        }

        ScalarKind.DECIMAL -> {
            BigDecimal((this as DataValue.DecimalWrapper).value)
        }

        else -> {
            unknownVariant(kind)
        }
    }

/** The float at [width]: a Double, or a Float that holds it exactly. */
private fun Double.atWidth(width: FloatWidth): Any {
    if (width != FloatWidth.THIRTY_TWO) return this
    val narrowed = toFloat()
    if (!narrowed.isFinite()) throw NativeBindingException("float32_out_of_range", "Float32 value is out of range.")
    if (narrowed.toDouble() != this) {
        throw NativeBindingException("float32_precision_loss", "Float32 cannot represent the authored value exactly.")
    }
    return narrowed
}

private class ScalarNativeBinding(
    override val checked: CheckedType,
    override val actualType: TypeUse.ScalarWrapper,
) : NativeBinding<Any?>,
    CheckedNativeBinding {
    override val provider: NativeBindingId = FRAMEWORK_NATIVE_BINDING
    override val signature: String = actualType.canonicalText

    override fun encode(value: Any?): DataValue =
        when (val kind = actualType.value) {
            ScalarKind.UNIT -> {
                DataValue.UNIT
            }

            ScalarKind.BOOLEAN -> {
                DataValue.BooleanWrapper(value as Boolean)
            }

            ScalarKind.TEXT -> {
                DataValue.StringValueWrapper(value as String)
            }

            ScalarKind.BYTES -> {
                DataValue.bytes(value as ByteArray)
            }

            is ScalarKind.IntegerWrapper -> {
                DataValue.integer(value.toBigInteger(kind.value.width))
            }

            is ScalarKind.FloatWrapper -> {
                when (kind.value.width) {
                    FloatWidth.THIRTY_TWO -> {
                        val number =
                            value as? Float
                                ?: throw NativeBindingException("wrong_native_float", "Float32 requires a Kotlin Float value.")
                        DataValue.FloatWrapper(number.toDouble())
                    }

                    FloatWidth.SIXTY_FOUR -> {
                        val number =
                            value as? Double
                                ?: throw NativeBindingException("wrong_native_float", "Float64 requires a Kotlin Double value.")
                        DataValue.FloatWrapper(number)
                    }

                    else -> {
                        unknownVariant(kind.value.width)
                    }
                }
            }

            ScalarKind.DECIMAL -> {
                DataValue.DecimalWrapper((value as BigDecimal).toPlainString())
            }

            ScalarKind.TIMESTAMP -> {
                DataValue.timestamp(value as kotlin.time.Instant)
            }

            ScalarKind.DURATION -> {
                DataValue.duration(value as kotlin.time.Duration)
            }

            ScalarKind.TYPE -> {
                DataValue.TypeUseWrapper((value as Type).use)
            }

            ScalarKind.VALUE_LOCATION -> {
                DataValue.ValueLocationWrapper(value as ValueLocation)
            }

            else -> {
                unknownVariant(kind)
            }
        }

    override fun decode(value: CompleteValue): Any? = value.value.scalarValue(actualType.value)

    /** The value at its Kotlin width: an integer narrowed or widened to its declared width, a float to Float or Double. */
    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): Any? {
        val resolved = values.resolve(value)
        return when (val kind = actualType.value) {
            is ScalarKind.IntegerWrapper -> {
                resolved.toBigInteger(kind.value.width).toNativeInteger(kind.value.width)
            }

            is ScalarKind.FloatWrapper -> {
                if (kind.value.width ==
                    FloatWidth.THIRTY_TWO
                ) {
                    (resolved as Number).toFloat()
                } else {
                    (resolved as Number).toDouble()
                }
            }

            else -> {
                resolved
            }
        }
    }

    override fun toValue(
        value: Any?,
        values: EvaluationValues,
    ): Any? = if (value is BigDecimal) value.formulaForm() else value
}

private class NullableNativeBinding(
    override val checked: CheckedType,
    override val actualType: TypeUse.NullableWrapper,
    resolveInner: () -> NativeBinding<*>,
) : NativeBinding<Any?>,
    CheckedNativeBinding {
    override val provider: NativeBindingId = FRAMEWORK_NATIVE_BINDING
    private val inner by lazy(LazyThreadSafetyMode.SYNCHRONIZED, resolveInner)
    override val signature: String get() = "nullable(${inner.signature})"

    override fun encode(value: Any?): DataValue = if (value == null) DataValue.NULL else inner.encodeAny(value)

    override fun decode(value: CompleteValue): Any? = if (value.value == DataValue.NULL) null else inner.decodeAuthoredAny(value.value)

    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): Any? = values.resolve(value)?.let { inner.fromValueAny(it, values) }

    override fun toValue(
        value: Any?,
        values: EvaluationValues,
    ): Any? = value?.let { inner.toValueAny(it, values) }
}

/** A patch keeps only supplied keys. Its checked field types determine where nested patches begin. */
private class PatchNativeBinding(
    private val application: NamedTypeUse,
    override val checked: CheckedType,
    private val binding: (TypeUse) -> NativeBinding<*>,
    private val whole: (NamedTypeUse, Any) -> Patch<*>,
) : NativeBinding<Patch<*>>,
    CheckedNativeBinding {
    private val target = requireNotNull(application.arguments.single().named)
    override val actualType = application.use
    override val provider = FRAMEWORK_NATIVE_BINDING
    override val signature = actualType.canonicalText
    override val nativeClass = Patch::class

    override fun encode(value: Patch<*>): DataValue =
        DataValue.named(application, DataValue.record(write(value) { type, child -> binding(type).encodeAny(child) }))

    override fun decode(value: CompleteValue): Patch<*> =
        read(value.payload<DataValue.RecordWrapper>().value.fieldMap) { type, child -> binding(type).decodeAuthoredAny(child) }

    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): Patch<*> {
        val record = values.resolve(value) as? RecordValue ?: values.fail("Expected a patch of ${target.definition}.")
        if (record.type != actualType) values.fail("Unexpected patch type ${record.type}.")
        return read(record.fields) { type, child -> binding(type).fromValueAny(values.resolve(child), values) }
    }

    override fun toValue(
        value: Patch<*>,
        values: EvaluationValues,
    ): RecordValue = RecordValue(actualType, write(value) { type, child -> binding(type).toValueAny(child, values) })

    private fun <V> read(
        fields: Map<String, V>,
        convert: (TypeUse, V) -> Any?,
    ): Patch<*> =
        Patch<Any?>(
            target,
            fields.mapValues { (key, value) ->
                val type = fieldType(key)
                val child = convert(type, value)
                if (type.named?.definition == StandardTypes.Patch.id) {
                    val nested = child as Patch<*>
                    Assignment.Nested(nested.type.definition, nested.fields)
                } else {
                    Assignment.Value(child)
                }
            },
        )

    private fun <V> write(
        value: Patch<*>,
        convert: (TypeUse, Any?) -> V,
    ): Map<String, V> {
        require(value.type == target) { "A patch for ${value.type} cannot supply $target." }
        return value.fields.mapValues { (key, assignment) ->
            val type = fieldType(key)
            val child =
                when (assignment) {
                    is Assignment.Nested -> {
                        val owner =
                            requireNotNull(
                                type.named
                                    ?.arguments
                                    ?.singleOrNull()
                                    ?.named,
                            )
                        require(owner.definition == assignment.owner && type.named?.definition == StandardTypes.Patch.id)
                        Patch<Any?>(owner, assignment.fields)
                    }

                    is Assignment.Value -> {
                        val named = type.named
                        if (named?.definition == StandardTypes.Patch.id) {
                            whole(requireNotNull(named.arguments.single().named), requireNotNull(assignment.value))
                        } else {
                            assignment.value
                        }
                    }
                }
            convert(type, child)
        }
    }

    private fun fieldType(key: String) = requireNotNull(checked.schema.fields.findByKey(key)) { "Unknown contribution field $key." }.type
}

private class IntRangeNativeBinding(
    private val application: NamedTypeUse,
    override val checked: CheckedType,
    resolveBound: () -> NativeBinding<*>,
) : NativeBinding<IntRange>,
    CheckedNativeBinding {
    override val actualType: TypeUse = application.use
    override val provider: NativeBindingId = FRAMEWORK_NATIVE_BINDING
    override val signature: String = "intRange"
    override val nativeClass: kotlin.reflect.KClass<*> = IntRange::class
    private val bound by lazy(LazyThreadSafetyMode.SYNCHRONIZED, resolveBound)

    override fun encode(value: IntRange): DataValue =
        DataValue.named(application, DataValue.record("first" to bound.encodeAny(value.first), "last" to bound.encodeAny(value.last)))

    override fun decode(value: CompleteValue): IntRange {
        val record = value.payload<DataValue.RecordWrapper>()

        fun bound(name: String): Int =
            bound.decodeAuthoredAny(
                record.field(name) ?: throw NativeBindingException("missing_native_field", "Missing native field $name."),
            ) as Int
        return IntRange(bound("first"), bound("last"))
    }

    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): IntRange {
        val fields = (values.force(value) as RecordValue).fields
        return IntRange(fields.getValue("first") as Int, fields.getValue("last") as Int)
    }

    override fun toValue(
        value: IntRange,
        values: EvaluationValues,
    ): Any? = RecordValue(actualType, mapOf("first" to value.first, "last" to value.last))
}

@OptIn(GeneratedSdkApi::class)
private class BoundPathNativeBinding(
    private val application: NamedTypeUse,
    override val checked: CheckedType,
) : NativeBinding<BoundPath<*>>,
    CheckedNativeBinding {
    override val actualType: TypeUse = application.use
    override val provider: NativeBindingId = FRAMEWORK_NATIVE_BINDING
    override val signature: String = "boundPath(${application.arguments.single().canonicalText})"
    override val nativeClass: kotlin.reflect.KClass<*> = BoundPath::class
    private val expected = application.arguments.single()

    override fun encode(value: BoundPath<*>): DataValue =
        DataValue.named(application, DataValue.ValueLocationWrapper(value.location.also { requireExpected(value) }))

    override fun decode(value: CompleteValue): BoundPath<*> =
        try {
            (value.value as DataValue.NamedWrapper).boundPath()
        } catch (invalid: IllegalArgumentException) {
            throw NativeBindingException("invalid_location", invalid.message.orEmpty()).initCause(invalid)
        }

    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): BoundPath<*> {
        val named = values.resolve(value) as? NamedValue ?: values.fail("Expected a ${actualType.canonicalText}.")
        return boundPath<Any?>(named.value as ValueLocation, expected)
    }

    override fun toValue(
        value: BoundPath<*>,
        values: EvaluationValues,
    ): Any? = NamedValue(actualType, value.location.also { requireExpected(value) })

    private fun requireExpected(path: BoundPath<*>) {
        if (path.expected != expected) {
            throw NativeBindingException(
                "wrong_field_type",
                "$path takes ${path.expected.canonicalText}, not ${expected.canonicalText}.",
            )
        }
    }
}

private class ListNativeBinding(
    private val application: NamedTypeUse,
    override val checked: CheckedType,
    resolveItem: () -> NativeBinding<*>,
) : NativeBinding<List<*>>,
    CheckedNativeBinding {
    override val actualType: TypeUse = application.use
    override val provider: NativeBindingId = FRAMEWORK_NATIVE_BINDING
    private val item by lazy(LazyThreadSafetyMode.SYNCHRONIZED, resolveItem)
    override val signature: String get() = "list(${item.signature})"

    override fun encode(value: List<*>): DataValue =
        DataValue.named(
            application,
            DataValue.listValue(
                value.mapIndexed {
                    index,
                    element,
                    ->
                    ListItem(id = generatedItemId(index), value = item.encodeAny(element))
                },
            ),
        )

    override fun decode(value: CompleteValue): List<*> =
        value.payload<DataValue.ListValueWrapper>().items.map {
            item.decodeAuthoredAny(it.value)
        }

    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): List<*> = (values.resolve(value) as List<*>).map { item.fromValueAny(it, values) }

    override fun toValue(
        value: List<*>,
        values: EvaluationValues,
    ): Any? = value.map { item.toValueAny(it, values) }
}

private class SetNativeBinding(
    private val application: NamedTypeUse,
    override val checked: CheckedType,
    resolveItem: () -> NativeBinding<*>,
) : NativeBinding<Set<*>>,
    CheckedNativeBinding {
    override val actualType: TypeUse = application.use
    override val provider: NativeBindingId = FRAMEWORK_NATIVE_BINDING
    private val item by lazy(LazyThreadSafetyMode.SYNCHRONIZED, resolveItem)
    override val signature: String get() = "set(${item.signature})"

    override fun encode(value: Set<*>): DataValue =
        DataValue.named(
            application,
            DataValue.setValue(
                value.mapIndexed {
                    index,
                    element,
                    ->
                    ListItem(id = generatedItemId(index), value = item.encodeAny(element))
                },
            ),
        )

    override fun decode(value: CompleteValue): Set<*> {
        val authored = value.payload<DataValue.SetValueWrapper>().items.map { it.value }
        if (authored.map(DataValue::identityKey).distinct().size != authored.size) {
            throw NativeBindingException("duplicate_set_value", "A native Set cannot preserve duplicate authored values.")
        }
        val decoded = authored.map { row -> item.decodeAuthoredAny(row) }
        if (decoded.distinct().size != decoded.size) {
            throw NativeBindingException("duplicate_set_value", "A native Set cannot preserve duplicate authored values.")
        }
        return decoded.toSet()
    }

    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): Set<*> = (values.resolve(value) as Set<*>).mapTo(LinkedHashSet()) { item.fromValueAny(it, values) }

    override fun toValue(
        value: Set<*>,
        values: EvaluationValues,
    ): Any? = value.mapTo(LinkedHashSet()) { item.toValueAny(it, values) }
}

private class MapNativeBinding(
    private val application: NamedTypeUse,
    override val checked: CheckedType,
    resolveKey: () -> NativeBinding<*>,
    resolveValue: () -> NativeBinding<*>,
) : NativeBinding<Map<*, *>>,
    CheckedNativeBinding {
    override val actualType: TypeUse = application.use
    override val provider: NativeBindingId = FRAMEWORK_NATIVE_BINDING
    private val key by lazy(LazyThreadSafetyMode.SYNCHRONIZED, resolveKey)
    private val value by lazy(LazyThreadSafetyMode.SYNCHRONIZED, resolveValue)
    override val signature: String get() = "map(${key.signature},${value.signature})"

    override fun encode(value: Map<*, *>): DataValue =
        DataValue.named(
            application,
            DataValue.mapValue(
                value.entries.mapIndexed { index, entry ->
                    MapRow(id = generatedItemId(index), key = key.encodeAny(entry.key), value = this.value.encodeAny(entry.value))
                },
            ),
        )

    override fun decode(value: CompleteValue): Map<*, *> {
        val authored = value.payload<DataValue.MapValueWrapper>().rows
        if (authored.map { it.key.identityKey() }.distinct().size != authored.size) {
            throw NativeBindingException("duplicate_map_key", "A native Map cannot preserve duplicate authored keys.")
        }
        val rows =
            authored.map { row ->
                key.decodeAuthoredAny(row.key) to this.value.decodeAuthoredAny(row.value)
            }
        if (rows.map(Pair<*, *>::first).distinct().size != rows.size) {
            throw NativeBindingException("duplicate_map_key", "A native Map cannot preserve duplicate authored keys.")
        }
        return rows.toMap()
    }

    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): Map<*, *> =
        (values.resolve(value) as Map<*, *>).entries.associateTo(LinkedHashMap()) { (key, item) ->
            this.key.fromValueAny(key, values) to this.value.fromValueAny(item, values)
        }

    override fun toValue(
        value: Map<*, *>,
        values: EvaluationValues,
    ): Any? =
        value.entries.associateTo(LinkedHashMap()) { (key, item) ->
            this.key.toValueAny(key, values) to
                this.value.toValueAny(item, values)
        }
}

private class LinkNativeBinding(
    private val application: NamedTypeUse,
    override val checked: CheckedType,
    private val endpoint: EndpointId,
) : NativeBinding<Ref<*, *>>,
    CheckedNativeBinding {
    override val actualType: TypeUse = application.use
    override val provider: NativeBindingId = FRAMEWORK_NATIVE_BINDING
    override val signature: String = "link(${endpoint.value})"

    override fun encode(value: Ref<*, *>): DataValue =
        DataValue.named(
            application,
            DataValue.createLink(
                endpoint = endpoint,
                target = LinkTarget(resource = value.target.toSkir(), opposite = value.opposite, inlet = value.inlet?.toSkir()),
            ),
        )

    override fun decode(value: CompleteValue): Ref<*, *> {
        val link = value.payload<DataValue.LinkWrapper>()
        if (link.endpoint != endpoint) {
            throw NativeBindingException("wrong_link_endpoint", "The authored link endpoint does not match its native binding.")
        }
        val target = link.value.target
        return Ref<RelationshipEndpoint<Resource, Resource>, Resource>(
            target.resource.toResourceId(),
            target.opposite,
            target.inlet?.toResourceId(),
        )
    }

    override fun fromValue(
        value: Any?,
        values: EvaluationValues,
    ): Ref<*, *> = values.resolve(value) as? Ref<*, *> ?: values.fail("Expected a reference, got $value.")

    override fun toValue(
        value: Ref<*, *>,
        values: EvaluationValues,
    ): Any? = value
}

private fun NativeBinding<*>.encodeAny(value: Any?): DataValue {
    @Suppress("UNCHECKED_CAST")
    return (this as NativeBinding<Any?>).encode(value)
}

private fun NativeBinding<*>.decodeAny(value: CompleteValue): Any? = decode(value)

/** The Kotlin value of an evaluation [value], through a binding of any type. */
fun NativeBinding<*>.fromValueAny(
    value: Any?,
    values: EvaluationValues,
): Any? = fromValue(value, values)

/** The evaluation value of a Kotlin [value], through a binding of any type. */
fun NativeBinding<*>.toValueAny(
    value: Any?,
    values: EvaluationValues,
): Any? {
    @Suppress("UNCHECKED_CAST")
    return (this as NativeBinding<Any?>).toValue(value, values)
}

/** The definition of Var. */
internal val VAR_DEFINITION: TypeDefinitionId = TypeDefinitionId.declared(VAR_TYPE_ID)

/** The case of Var that holds a value as written. */
internal val VAR_VALUE: TypeDefinitionId = VAR_DEFINITION.member("Value")

/** Where a value handed to a binding stands: it belongs to no resource. */
private val NATIVE_VALUE = ResourceId("native")

private fun NativeBinding<*>.decodeAuthoredAny(value: DataValue): Any? =
    if (this is AuthoredNativeBinding) decodeAuthored(value) else decodeAny(complete(this, value))

private fun complete(
    binding: NativeBinding<*>,
    value: DataValue,
): CompleteValue {
    val checked =
        (binding as? CheckedNativeBinding)?.checked
            ?: throw NativeBindingException("nested_binding_schema_unavailable", "The nested native binding has no checked schema.")
    return checked.complete(value).requireComplete()
}

private fun CompletenessResult.requireComplete(): CompleteValue =
    when (this) {
        is CompletenessResult.Complete -> value
        is CompletenessResult.Unfinished -> throw NativeBindingException("unfinished_native_value", locations.joinToString())
        is CompletenessResult.Invalid -> throw NativeBindingException("invalid_native_value", problems.joinToString())
    }

private inline fun <reified T : DataValue> CompleteValue.payload(): T {
    val payload = (value as? DataValue.NamedWrapper)?.payload ?: value
    return payload as? T ?: throw NativeBindingException("wrong_native_representation", "Expected ${T::class.simpleName}.")
}

private fun Any?.toBigInteger(width: IntegerWidth): BigInteger =
    when (this) {
        is Byte -> BigInteger.valueOf(toLong())
        is Short -> BigInteger.valueOf(toLong())
        is Int -> BigInteger.valueOf(toLong())
        is Long -> BigInteger.valueOf(this)
        is UByte -> BigInteger.valueOf(toLong())
        is UShort -> BigInteger.valueOf(toLong())
        is UInt -> BigInteger(toString())
        is ULong -> BigInteger(toString())
        is BigInteger -> this
        else -> throw NativeBindingException("wrong_native_integer", "Unsupported $width native integer value.")
    }

private fun BigInteger.toNativeInteger(width: IntegerWidth): Any =
    when (width) {
        IntegerWidth.SIGNED_EIGHT -> toByte()
        IntegerWidth.SIGNED_SIXTEEN -> toShort()
        IntegerWidth.SIGNED_THIRTY_TWO -> toInt()
        IntegerWidth.SIGNED_SIXTY_FOUR -> toLong()
        IntegerWidth.UNSIGNED_EIGHT -> toInt().toUByte()
        IntegerWidth.UNSIGNED_SIXTEEN -> toInt().toUShort()
        IntegerWidth.UNSIGNED_THIRTY_TWO -> toLong().toUInt()
        IntegerWidth.UNSIGNED_SIXTY_FOUR -> toString().toULong()
        else -> unknownVariant(width)
    }

private fun generatedItemId(index: Int): ItemId = ItemId(value = "native:$index")

package com.typewritermc.authoring

import com.typewritermc.authoring.record
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.actualType
import com.typewritermc.types.bytes
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.duration
import com.typewritermc.types.enumCases
import com.typewritermc.types.field
import com.typewritermc.types.fieldMap
import com.typewritermc.types.fields
import com.typewritermc.types.integer
import com.typewritermc.types.isInstantiable
import com.typewritermc.types.items
import com.typewritermc.types.listValue
import com.typewritermc.types.mapValue
import com.typewritermc.types.member
import com.typewritermc.types.named
import com.typewritermc.types.parts
import com.typewritermc.types.payload
import com.typewritermc.types.record
import com.typewritermc.types.rows
import com.typewritermc.types.setValue
import com.typewritermc.types.storedUse
import com.typewritermc.types.unknownVariant
import com.typewritermc.types.use
import com.typewritermc.types.walk
import skirout.editor.v1.catalog.InputAnswer
import skirout.editor.v1.catalog.PreparationDraft
import skirout.editor.v1.catalog.PreparationOperation
import skirout.editor.v1.catalog.PreparationTarget
import skirout.editor.v1.catalog.PrepareValueResult
import skirout.editor.v1.catalog.PreparedContent
import skirout.editor.v1.catalog.PreparedValue
import skirout.editor.v1.catalog.RequiredInput
import skirout.editor.v1.catalog.ValuePreparationRequest
import skirout.editor.v1.diagnostic.InitializationDiagnostic
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.PartialSchema
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.ResolvedField
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.math.BigInteger

/**
 * Prepares editable values from catalog schemas, supplied content, and generated Kotlin constructor defaults.
 *
 * Ordinary defaults fill values that have no omitted constructor default. Omitted defaults are sampled only when
 * their constructor inputs are complete; otherwise their paths remain deferred in a caller owned continuation.
 * Resumption validates that continuation against this catalog before accepting answers and retrying deferred work.
 * Constructor sampling can execute user code. The runtime keeps no preparation session between calls.
 */
class DefaultInitializationRuntime(
    private val catalog: CheckedCatalog,
    private val bindings: NativeBindingRegistry,
) : InitializationRuntime {
    override suspend fun prepare(request: ValuePreparationRequest): PreparedValue = prepareNow(request)

    override suspend fun step(operation: PreparationOperation): PrepareValueResult = stepNow(operation)

    /** Evaluates a portable continuation without retaining caller state in this runtime. */
    fun stepNow(operation: PreparationOperation): PrepareValueResult {
        val request: ValuePreparationRequest
        val context: DefaultInitializationContext
        when (operation) {
            is PreparationOperation.StartWrapper -> {
                request = operation.value
                context = DefaultInitializationContext()
            }

            is PreparationOperation.ResumeWrapper -> {
                val draft = operation.value.draft
                val invalid = validateContinuation(draft, operation.value.answers)
                if (invalid != null) return PrepareValueResult.UnavailableErrorWrapper(draft.copy(findings = listOf(invalid)))
                var value = draft.content.portableValue()
                for (answer in operation.value.answers) {
                    value = (value.writeField(answer.path, answer.value) as ValueReplacement.Replaced).value
                }
                request =
                    ValuePreparationRequest(catalog = draft.catalog, target = draft.target, suppliedValue = value, presets = emptyList())
                context = DefaultInitializationContext(draft.pendingDefaults.toSet(), resuming = true)
            }

            else -> {
                unknownVariant(operation)
            }
        }
        val prepared = evaluate(request, context)
        val requirements = requiredInputs(request.target, prepared.content, context.deferred)
        val draft =
            PreparationDraft(
                catalog = request.catalog,
                target = request.target,
                content = prepared.content,
                pendingDefaults = context.deferred.toList(),
                requiredInputs = requirements,
                findings = prepared.findings,
            )
        // A prepared record is the payload of its complete type, so it is admitted as a value of that type.
        val admitted =
            when (val target = request.target) {
                is PreparationTarget.ValueWrapper -> {
                    target.value to prepared.content.portableValue()
                }

                is PreparationTarget.RecordWrapper -> {
                    completeUse(target.value)?.let {
                        it.use to
                            DataValue.named(it, prepared.content.portableValue())
                    }
                }

                else -> {
                    unknownVariant(target)
                }
            }
        val failed =
            context.unavailable || admitted == null || !admissibleInput(admitted.first, admitted.second) ||
                request.catalog != catalog.generation || requirements.any { catalog.resolve(it.expected) is Resolution.Invalid }
        return when {
            failed -> PrepareValueResult.UnavailableErrorWrapper(draft)
            requirements.isNotEmpty() -> PrepareValueResult.NeedsInputWrapper(draft)
            context.deferred.isNotEmpty() -> PrepareValueResult.UnavailableErrorWrapper(draft)
            else -> PrepareValueResult.ReadyWrapper(PreparedValue(content = draft.content, findings = draft.findings))
        }
    }

    private fun validateContinuation(
        draft: PreparationDraft,
        answers: List<InputAnswer>,
    ): InitializationDiagnostic? {
        fun invalid(message: String) =
            InitializationDiagnostic(field = null, code = "invalid_preparation_continuation", message = message, relativePath = null)
        if (draft.catalog != catalog.generation) return invalid("The preparation catalog changed.")
        when (val target = draft.target) {
            is PreparationTarget.RecordWrapper -> {
                if ((draft.content as? PreparedContent.RecordWrapper)?.record?.configuration != target.value) {
                    return invalid("The prepared record does not match its requested selection.")
                }
            }

            is PreparationTarget.ValueWrapper -> {
                if (draft.content !is PreparedContent.ValueWrapper) {
                    return invalid("Value preparation requires value content.")
                }
            }

            else -> {
                unknownVariant(target)
            }
        }
        val validDefaults = linkedSetOf<ValuePath>()
        walkPrepared(draft.target, draft.content) { path, _, value, declaring ->
            if (declaring?.hasConstructorDefault == true && value == DataValue.UNFILLED) {
                validDefaults += path
            }
        }
        if (!validDefaults.containsAll(draft.pendingDefaults)) return invalid("A pending default is not an omitted constructor field.")
        val required = requiredInputs(draft.target, draft.content, draft.pendingDefaults.toSet())
        if ((required.toSet() != draft.requiredInputs.toSet()) ||
            (required.size != draft.requiredInputs.size)
        ) {
            return invalid("The preparation inputs do not match its typed content.")
        }
        if (answers.map { it.path }.toSet().size != answers.size) return invalid("An input was answered more than once.")
        for (answer in answers) {
            val input =
                required.singleOrNull { it.path == answer.path }
                    ?: return invalid("The answer does not belong to a pending input.")
            if (answer.value == DataValue.UNFILLED) return invalid("The answer is unfinished.")
            if (!admissibleInput(input.expected, answer.value)) return invalid("The answer does not match its applied type.")
        }
        return null
    }

    /**
     * Whether [value] may stand at [expected] in a preparation: fit's verdict at every position, except that unfilled
     * is allowed anywhere and a record must be instantiable. A set holding the same value twice or a map holding the
     * same key twice is left to fit.
     */
    private fun admissibleInput(
        expected: TypeUse,
        value: DataValue,
    ): Boolean = admissible(Position(expected, value, ValueLocation.of(PREPARED_ROOT)))

    private fun admissible(position: Position): Boolean {
        if (position.value == DataValue.UNFILLED) return true
        val opened = catalog.open(position)
        if (opened.standing != Standing.Fits) return false
        return when (opened) {
            is Opened.Null, is Opened.Unfilled -> {
                true
            }

            is Opened.Record -> {
                admissibleRecord(opened)
            }

            is Opened.Items -> {
                opened.stored == opened.representation.kind &&
                    opened.items
                        .map { it.id }
                        .toSet()
                        .size == opened.items.size &&
                    opened.children.all(::admissible)
            }

            is Opened.Mapping -> {
                opened.rows
                    .map { it.id }
                    .toSet()
                    .size == opened.rows.size && opened.children.all(::admissible)
            }

            is Opened.Scalar, is Opened.Link -> {
                admissibleLeaf(position)
            }

            is Opened.Opaque -> {
                false
            }
        }
    }

    /** An instantiable record whose every supplied field its type declares and admits. */
    private fun admissibleRecord(opened: Opened.Record): Boolean =
        opened.shape?.isInstantiable() == true &&
            opened.record.fields.all { supplied -> opened.fields.any { it.key == supplied.name } } &&
            opened.fields.filter { opened.record.field(it.key) != null }.all { admissible(opened.field(it)) }

    /** A scalar or link that fit admits, finished or not. */
    private fun admissibleLeaf(position: Position): Boolean =
        when (completeSample(position.declared.withoutNull, position.value)) {
            is CompletenessResult.Complete, is CompletenessResult.Unfinished -> true
            is CompletenessResult.Invalid, null -> false
        }

    private fun requiredInputs(
        target: PreparationTarget,
        content: PreparedContent,
        pending: Set<ValuePath>,
    ): List<RequiredInput> {
        val inputs = linkedMapOf<ValuePath, RequiredInput>()
        walkPrepared(target, content) { path, type, value, _ ->
            if ((value == DataValue.UNFILLED || (value is DataValue.NamedWrapper && value.payload == DataValue.UNFILLED)) &&
                path !in pending
            ) {
                inputs[path] = RequiredInput(path = path, expected = type)
            }
        }
        return inputs.values.toList()
    }

    /**
     * Visits every position of [content] in pre order with the type its position declares, the value stored there, and
     * the field that declares it when it is a field. It goes below each value by its own type,
     * whether or not that type fits its position, and never below an unfilled or null value.
     */
    private fun walkPrepared(
        target: PreparationTarget,
        content: PreparedContent,
        visit: (ValuePath, TypeUse, DataValue, ResolvedField?) -> Unit,
    ) {
        fun walk(
            position: Position,
            declaring: ResolvedField? = null,
        ) {
            visit(position.at.path, position.declared, position.value, declaring)
            when (val opened = catalog.open(position)) {
                is Opened.Record -> {
                    if (position.actual !is TypeUse.NamedWrapper) return
                    opened.fields.forEach { field -> walk(opened.field(field), field) }
                }

                is Opened.Branch -> {
                    opened.children.forEach { walk(it) }
                }

                else -> {}
            }
        }
        val type =
            when (target) {
                is PreparationTarget.ValueWrapper -> target.value
                is PreparationTarget.RecordWrapper -> completeUse(target.value)?.use
                else -> unknownVariant(target)
            } ?: return
        walk(Position(type, content.portableValue(), ValueLocation.of(PREPARED_ROOT)))
    }

    /**
     * [value] at [type] rebuilt for a resumed preparation: each record is prepared again by its own type, so omitted
     * defaults and answers land, and every list, set and map is rebuilt item by item. For presets only what lies on a
     * preset's path is rebuilt, so existing records beside it are kept. A value of a type that does not
     * resolve, or not of its type's form, stays as it is; a record with an undeclared field stays too, with a finding.
     */
    private fun resumeValue(
        type: TypeUse,
        value: DataValue,
        context: DefaultInitializationContext,
        findings: MutableList<InitializationDiagnostic>,
        path: ValuePath,
    ): DataValue = resume(Position(type, value, ValueLocation.of(PREPARED_ROOT, path)), context, findings)

    private fun resume(
        position: Position,
        context: DefaultInitializationContext,
        findings: MutableList<InitializationDiagnostic>,
    ): DataValue {
        val value = position.value
        val rebuilt =
            when (val opened = catalog.open(position)) {
                is Opened.Record -> {
                    resumeRecord(opened, context, findings) ?: return value
                }

                is Opened.Items -> {
                    val items =
                        opened.items.map { item ->
                            val child = opened.item(item)
                            if (context.rebuilds(child.at.path)) item.copy(value = resume(child, context, findings)) else item
                        }
                    if (opened.stored == CollectionKind.SET) DataValue.setValue(items) else DataValue.listValue(items)
                }

                is Opened.Mapping -> {
                    DataValue.mapValue(
                        opened.rows.map { row ->
                            val key = opened.key(row)
                            val value = opened.value(row)
                            row.copy(
                                key = if (context.rebuilds(key.at.path)) resume(key, context, findings) else row.key,
                                value = if (context.rebuilds(value.at.path)) resume(value, context, findings) else row.value,
                            )
                        },
                    )
                }

                else -> {
                    return value
                }
            }
        return if (value is DataValue.NamedWrapper) DataValue.named(value.actualType, rebuilt) else rebuilt
    }

    /** The record [opened] prepared again by its own type, or null when it holds a field that type does not declare. */
    private fun resumeRecord(
        opened: Opened.Record,
        context: DefaultInitializationContext,
        findings: MutableList<InitializationDiagnostic>,
    ): DataValue? {
        val path = opened.position.at.path
        val record = opened.record
        if (record.fields.any { supplied -> opened.fields.none { it.key == supplied.name } }) {
            findings +=
                InitializationDiagnostic(
                    field = null,
                    code = "unknown_field",
                    message = "The continuation contains an undeclared field.",
                    relativePath = path,
                )
            return null
        }
        val checked = (catalog.resolve(opened.position.actual) as? Resolution.Ready)?.value ?: return null
        val prepared = prepareRecordFields(checked, record.value.fieldMap, context, path)
        findings += prepared.findings
        return DataValue.record(prepared.fields)
    }

    fun prepareNow(request: ValuePreparationRequest): PreparedValue = evaluate(request, DefaultInitializationContext())

    private fun evaluate(
        request: ValuePreparationRequest,
        context: DefaultInitializationContext,
    ): PreparedValue {
        if (request.catalog != catalog.generation) {
            context.unavailable = true
            return unavailable(request, "catalog_generation_mismatch", "The initialization request uses a different catalog generation.")
        }
        val supplied =
            when (val presetting = writePresets(request)) {
                is Presetting.Refused -> {
                    context.unavailable = true
                    return unavailable(request, presetting.finding)
                }

                is Presetting.Written -> {
                    context.adopt(presetting.records)
                    request.copy(suppliedValue = presetting.supplied, presets = emptyList())
                }
            }
        val prepared =
            when (val target = supplied.target) {
                is PreparationTarget.ValueWrapper -> prepareValue(supplied, target.value, context)
                is PreparationTarget.RecordWrapper -> prepareRecord(supplied, target.value, context)
                else -> unknownVariant(target)
            }
        // Every waiting preset lands when its field is prepared; one left over is refused, so none vanishes unreported.
        if (context.presetsWaiting.isEmpty()) return prepared
        context.unavailable = true
        return prepared.copy(findings = prepared.findings + context.presetsWaiting.keys.map { presetUnderAbstract(it).finding })
    }

    /**
     * The supplied value of [request] with each preset written at its path the way a resume answer is, and the paths of
     * the records the presets were written into, which preparation then makes whole by their types. A record a path
     * passes through that holds nothing yet is made empty by the type its position declares, and its path is kept apart:
     * preparation places what was written into it into the value the containing record's constructor default gives
     * that field, when the record has one. A preset below a field that holds nothing and whose declared type is a record
     * no value can be made of without choosing a type waits for the value the containing record's constructor default
     * gives that field, and is written into it once preparation samples it. The first preset below such a field without
     * that default, whose path no schema reaches, or whose value its position does not admit is refused with a finding.
     */
    private fun writePresets(request: ValuePreparationRequest): Presetting {
        val unchanged = Presetting.Written(request.suppliedValue, PresetRecords())
        if (request.presets.isEmpty()) return unchanged
        var root =
            when (val target = request.target) {
                is PreparationTarget.ValueWrapper -> {
                    Position(target.value, request.suppliedValue ?: DataValue.UNFILLED, ValueLocation.of(PREPARED_ROOT))
                }

                is PreparationTarget.RecordWrapper -> {
                    recordPresetRoot(target.value, suppliedRecord(request) ?: return unchanged)
                }

                else -> {
                    unknownVariant(target)
                }
            }
        val records = PresetRecords()
        for (preset in request.presets) {
            root =
                when (val walk = writePreset(root ?: return presetUnreachable(preset.path), preset, records)) {
                    is Presetting.Refused -> return walk
                    is PresetWalk.Reached -> walk.root
                    is PresetWalk.Waiting -> walk.root
                }
        }
        return presetsWritten(request.target, checkNotNull(root).value, records)
    }

    /**
     * The root presets are written into for a record target of [selection] holding [fields], or null when the selection
     * is partial: a partial selection has no type below its root yet, so no preset reaches into it.
     */
    private fun recordPresetRoot(
        selection: TypeSelection,
        fields: Map<String, DataValue>,
    ): Position? =
        completeUse(selection)?.let { Position(it.use, DataValue.named(it, DataValue.record(fields)), ValueLocation.of(PREPARED_ROOT)) }

    /** The supplied value of [target] once its presets are written into [value], with the [records] they passed through. */
    private fun presetsWritten(
        target: PreparationTarget,
        value: DataValue,
        records: PresetRecords,
    ): Presetting.Written =
        when (target) {
            is PreparationTarget.RecordWrapper -> {
                // The record's own fields are prepared as the target, so its root is no record to make whole.
                records.passed -= ValuePath.root
                Presetting.Written((value as DataValue.NamedWrapper).payload, records)
            }

            else -> {
                Presetting.Written(value, records)
            }
        }

    /**
     * [root] with [preset] written at its path, adding to [records] each record the path passes through. Refuses a path
     * that is not a chain of fields, that no schema reaches, or whose field does not admit the preset value.
     */
    private fun writePreset(
        root: Position,
        preset: InputAnswer,
        records: PresetRecords,
    ): PresetWalk {
        val path = preset.path
        if (path.segments.isEmpty()) return presetUnreachable(path)
        val reached =
            when (val walk = walkPreset(root, path, records)) {
                is Presetting.Refused -> {
                    return walk
                }

                is PresetWalk.Reached -> {
                    walk
                }

                is PresetWalk.Waiting -> {
                    records.waiting.getOrPut(walk.field) { mutableListOf() } += preset
                    return walk
                }
            }
        if (!admissible(reached.leaf.copy(value = preset.value))) {
            return presetRefused("preset_type_mismatch", "The preset value does not match the type of its field.", path)
        }
        return reached.copy(root = reached.root.written(path, preset.value))
    }

    /**
     * Walks from [root] down to the field at [path], adding each record on the way to [records] and making each that
     * holds nothing yet empty by its type. Stops at an empty field whose declared type is not chosen yet when the record
     * holding it has a constructor default for it, since only that default's value tells which fields lie below.
     * Refuses such a field without that default and a path no schema reaches.
     */
    private fun walkPreset(
        root: Position,
        path: ValuePath,
        records: PresetRecords,
    ): PresetWalk {
        var written = root
        var position = root
        var holding: Opened? = null
        while (position.at.path.segments.size < path.segments.size) {
            val holder = position.at.path
            val opened =
                when (val stored = catalog.open(position)) {
                    is Opened.Unfilled, is Opened.Null -> {
                        if (stored.shape?.isInstantiable() == false) {
                            if (holding.defaults(holder)) return PresetWalk.Waiting(holder, written)
                            return presetUnderAbstract(holder)
                        }
                        val made = emptyRecord(position.actual, stored.shape) ?: return presetUnreachable(path)
                        written = written.written(holder, made)
                        records.made += holder
                        catalog.open(position.copy(value = made))
                    }

                    else -> {
                        stored
                    }
                }
            records.passed += holder
            holding = opened
            position = opened.toward(path) ?: return presetUnreachable(path)
        }
        return PresetWalk.Reached(root = written, leaf = position)
    }

    /** Whether this is a record whose constructor gives its field at [field] a default value. */
    private fun Opened?.defaults(field: ValuePath): Boolean {
        val record = this as? Opened.Record ?: return false
        val name = (field.segments.lastOrNull() as? PathSegment.FieldWrapper)?.value?.name ?: return false
        return record.fields.singleOrNull { it.key == name }?.hasConstructorDefault == true
    }

    /**
     * [value] at [path], of [type], with the presets that waited for a concrete value there written into it, as the
     * walk writes presets. A preset it refuses is added to [findings] relative to the record at [holder], and leaves
     * [value] as it was.
     */
    private fun writeWaiting(
        type: TypeUse,
        value: DataValue,
        path: ValuePath,
        holder: ValuePath,
        context: DefaultInitializationContext,
        findings: MutableList<InitializationDiagnostic>,
    ): DataValue {
        val presets = context.presetsWaiting.remove(path) ?: return value
        var root = Position(type, value, ValueLocation.of(PREPARED_ROOT, path))
        val records = PresetRecords()
        for (preset in presets) {
            when (val walk = writePreset(root, preset, records)) {
                is Presetting.Refused -> {
                    context.unavailable = true
                    findings += walk.finding.relativeTo(holder)
                    return value
                }

                is PresetWalk.Reached -> {
                    root = walk.root
                }

                is PresetWalk.Waiting -> {
                    root = walk.root
                }
            }
        }
        context.adopt(records)
        return root.value
    }

    /** An empty record of [type], whose representation is [shape], when it is a record; its fields are left to preparation. */
    private fun emptyRecord(
        type: TypeUse,
        shape: ResolvedRepresentation?,
    ): DataValue? {
        val use = (type.expected as? TypeUse.NamedWrapper)?.value ?: return null
        return if (shape is ResolvedRepresentation.RecordWrapper) DataValue.named(use, DataValue.record(emptyMap())) else null
    }

    /** This position with [value] written at [path], which lies at or below it, the way a resume answer is written. */
    private fun Position.written(
        path: ValuePath,
        value: DataValue,
    ): Position =
        copy(
            value =
                if (path == at.path) {
                    value
                } else {
                    val below = ValuePath(segments = path.segments.drop(at.path.segments.size))
                    (this.value.writeField(below, value) as ValueReplacement.Replaced).value
                },
        )

    private fun prepareValue(
        request: ValuePreparationRequest,
        type: TypeUse,
        context: DefaultInitializationContext,
    ): PreparedValue {
        val findings = mutableListOf<InitializationDiagnostic>()
        val value =
            request.suppliedValue?.let {
                if (context.rebuilds(ValuePath.root)) resumeValue(type, it, context, findings, ValuePath.root) else it
            } ?: ordinaryDefault(type, context, findings, ValuePath.root)
        return PreparedValue(content = PreparedContent.ValueWrapper(value), findings = findings)
    }

    /** The complete type the creator's choices in [selection] make, or null while one is missing or it does not resolve. */
    private fun completeUse(selection: TypeSelection): NamedTypeUse? =
        ((catalog.authoredTypeOf(selection) as? Resolution.Ready)?.value as? ResourceType.Complete)?.checked?.use?.named

    private fun prepareRecord(
        request: ValuePreparationRequest,
        selection: TypeSelection,
        context: DefaultInitializationContext,
    ): PreparedValue {
        context.unavailable = true
        val suppliedFields =
            suppliedRecord(request) ?: return unavailable(request, "invalid_supplied_value", "Record preparation requires a record value.")
        val checked =
            when (val resolution = catalog.authoredTypeOf(selection)) {
                is Resolution.Invalid -> {
                    return unavailable(request, "invalid_type_selection", resolution.diagnostics.joinToString { it.code })
                }

                is Resolution.Ready -> {
                    when (val type = resolution.value) {
                        is ResourceType.Partial -> return preparePartial(request, selection, type.schema)
                        is ResourceType.Complete -> type.checked
                    }
                }
            }
        rejectUnknownFields(
            request,
            suppliedFields,
            checked.schema.fields.mapTo(linkedSetOf(), ResolvedField::key),
        )?.let { return it }
        context.unavailable = false
        val prepared = prepareRecordFields(checked, suppliedFields, context, ValuePath.root)
        return PreparedValue(
            content = PreparedContent.RecordWrapper(AuthoringRecord.of(selection, prepared.fields)),
            findings = prepared.findings,
        )
    }

    private fun prepareRecordFields(
        checked: CheckedType,
        suppliedFields: Map<String, DataValue>,
        context: DefaultInitializationContext,
        path: ValuePath,
    ): RecordPreparation {
        val fields = suppliedFields.toMutableMap()
        val inputs = linkedMapOf<FieldOwner, CompleteValue>()
        val findings = mutableListOf<InitializationDiagnostic>()
        val blockers = mutableListOf<InitializationDiagnostic>()
        val defaulted =
            checked.schema.fields
                .filter(ResolvedField::hasConstructorDefault)
                .mapTo(hashSetOf()) { FieldOwner(definition = it.declarationOwner, name = it.key) }
        // A record presets were written into from nothing is omitted too, so its default is sampled to hold them, and so
        // is an empty field presets wait below for a concrete value.
        val omitted =
            checked.schema.fields.filter { field ->
                val fieldPath = path.field(field.key)
                (
                    field.key !in suppliedFields ||
                        fieldPath in context.pending ||
                        fieldPath in context.presetMade ||
                        (fieldPath in context.presetsWaiting && suppliedFields[field.key].holdsNothing(field.type, fieldPath))
                ) &&
                    FieldOwner(definition = field.declarationOwner, name = field.key) in defaulted
            }
        checked.schema.fields.forEach { field ->
            val owner = FieldOwner(definition = field.declarationOwner, name = field.key)
            if (field in omitted) return@forEach
            val fieldFindings = mutableListOf<InitializationDiagnostic>()
            val value =
                (
                    suppliedFields[field.key]?.let { stored ->
                        val supplied = writeWaiting(field.type, stored, path.field(field.key), path, context, findings)
                        if (context.rebuilds(path.field(field.key))) {
                            resumeValue(field.type, supplied, context, fieldFindings, path.field(field.key))
                        } else {
                            supplied
                        }
                    } ?: ordinaryDefault(field.type, context, fieldFindings, path.field(field.key))
                ).also {
                    fields[field.key] = it
                }
            findings += fieldFindings.map { it.prepend(PathSegment.createField(name = field.key)) }
            if (omitted.isEmpty()) return@forEach
            val admittedValue = value
            when (val result = completeSample(field.type, admittedValue)) {
                is CompletenessResult.Complete -> {
                    inputs[owner] = result.value
                }

                is CompletenessResult.Unfinished -> {
                    blockers +=
                        result.locations.map { location ->
                            InitializationDiagnostic(
                                field = owner,
                                code = "unfinished_constructor_input",
                                message = "A constructor input is unfinished, so omitted defaults cannot be evaluated.",
                                relativePath =
                                    ValuePath(
                                        segments =
                                            listOf(PathSegment.createField(name = field.key)) + location.path.segments,
                                    ),
                            )
                        }
                }

                is CompletenessResult.Invalid -> {
                    context.unavailable = true
                    blockers +=
                        result.problems.map { problem ->
                            InitializationDiagnostic(
                                field = owner,
                                code = problem.code,
                                message = "A constructor input is invalid, so omitted defaults cannot be evaluated.",
                                relativePath =
                                    ValuePath(
                                        segments =
                                            listOf(PathSegment.createField(name = field.key)) + problem.location.path.segments,
                                    ),
                            )
                        }
                }

                null -> {
                    context.unavailable = true
                    blockers +=
                        InitializationDiagnostic(
                            field = owner,
                            code = "constructor_input_type_mismatch",
                            message = "A constructor input does not match its declared type.",
                            relativePath = ValuePath.root.field(field.key),
                        )
                }
            }
        }
        val capture =
            when {
                omitted.isEmpty() -> {
                    CaptureResult.Captured(emptyMap())
                }

                blockers.isNotEmpty() -> {
                    CaptureResult.Unavailable(blockers)
                }

                else -> {
                    bindings.sampleDefaults(checked, inputs).also {
                        if (it is CaptureResult.Unavailable) context.unavailable = true
                    }
                }
            }
        findings += (capture as? CaptureResult.Unavailable)?.reasons.orEmpty().map { it.atOwnField() }
        val captured = (capture as? CaptureResult.Captured)?.values.orEmpty()
        omitted.forEach { field ->
            val owner = FieldOwner(definition = field.declarationOwner, name = field.key)
            val fieldPath = path.field(field.key)
            if (fieldPath in context.presetsWaiting) {
                val default = captured[owner]
                fields[field.key] =
                    if (default == null) {
                        context.unavailable = true
                        context.presetsWaiting -= fieldPath
                        findings += presetUnderAbstract(ValuePath.root.field(field.key)).finding
                        DataValue.UNFILLED
                    } else {
                        val fieldFindings = mutableListOf<InitializationDiagnostic>()
                        resumeValue(
                            field.type,
                            writeWaiting(field.type, default, fieldPath, path, context, findings),
                            context,
                            fieldFindings,
                            fieldPath,
                        ).also { findings += fieldFindings.map { it.prepend(PathSegment.createField(name = field.key)) } }
                    }
                return@forEach
            }
            val presetsMade = suppliedFields[field.key]?.takeIf { fieldPath in context.presetMade }
            if (presetsMade != null) {
                val fieldFindings = mutableListOf<InitializationDiagnostic>()
                fields[field.key] = presetInto(field.type, captured[owner], presetsMade, context, fieldFindings, fieldPath)
                findings += fieldFindings.map { it.prepend(PathSegment.createField(name = field.key)) }
                return@forEach
            }
            fields[field.key] = captured[owner] ?: DataValue.UNFILLED
            if (owner !in captured) context.deferred += fieldPath
        }
        return RecordPreparation(fields, findings.distinct())
    }

    /**
     * The field at [path] whose record presets were written into from nothing, [made]: what was written lands in
     * [default], the value the containing record's constructor default gives the field, and the result is prepared
     * again by its type. Without such a value, or while it waits for an unfinished input, the field's type supplies
     * the other fields.
     */
    private fun presetInto(
        type: TypeUse,
        default: DataValue?,
        made: DataValue,
        context: DefaultInitializationContext,
        findings: MutableList<InitializationDiagnostic>,
        path: ValuePath,
    ): DataValue {
        val written = default?.let { Position(type, it, ValueLocation.of(PREPARED_ROOT, path)).holding(made, context) } ?: made
        return resumeValue(type, written, context, findings, path)
    }

    /**
     * The value of this position, a constructor default, with each field of [made] written into it, or [made] when
     * either is no record. A field below that was made from nothing too lands in the record this default holds there,
     * and every record made from nothing that now lands in this default leaves [DefaultInitializationContext.presetMade],
     * so no inner default replaces what the outer one chose.
     */
    private fun Position.holding(
        made: DataValue,
        context: DefaultInitializationContext,
    ): DataValue {
        val base = catalog.open(this) as? Opened.Record ?: return made
        val written = catalog.open(copy(value = made)) as? Opened.Record ?: return made
        context.presetMade -= at.path
        var result = this
        written.record.fields.forEach { field ->
            val below = at.path.field(field.name)
            val inner = base.fields.singleOrNull { it.key == field.name }?.let(base::field)
            val value = if (below in context.presetMade && inner != null) inner.holding(field.value, context) else field.value
            result = result.written(below, value)
        }
        return result.value
    }

    /** Whether this stored value, at [path] of [type], holds nothing: absent, unfilled or null. */
    private fun DataValue?.holdsNothing(
        type: TypeUse,
        path: ValuePath,
    ): Boolean =
        this == null ||
            when (catalog.open(Position(type, this, ValueLocation.of(PREPARED_ROOT, path)))) {
                is Opened.Unfilled, is Opened.Null -> true
                else -> false
            }

    private fun preparePartial(
        request: ValuePreparationRequest,
        selection: TypeSelection,
        partial: PartialSchema,
    ): PreparedValue {
        val supplied =
            suppliedRecord(request) ?: return unavailable(request, "invalid_supplied_value", "Record preparation requires a record value.")
        val knownKeys = partial.knownFields.mapTo(linkedSetOf(), ResolvedField::key)
        val dependentKeys = partial.dependentFields.mapTo(linkedSetOf()) { it.owner.name }
        rejectUnknownFields(request, supplied, knownKeys + dependentKeys)?.let { return it }
        supplied.keys.firstOrNull { it in dependentKeys }?.let { dependent ->
            val field = partial.dependentFields.single { it.owner.name == dependent }.owner
            return unavailable(
                request,
                InitializationDiagnostic(
                    field = field,
                    code = "dependent_field_type_unavailable",
                    message = "Field $dependent cannot be supplied until every type argument it uses is selected.",
                    relativePath = null,
                ),
            )
        }
        val findings = mutableListOf<InitializationDiagnostic>()
        val fields = linkedMapOf<String, DataValue>()
        partial.knownFields.forEach { field ->
            val fieldFindings = mutableListOf<InitializationDiagnostic>()
            fields[field.key] =
                supplied[field.key]
                    ?: if (field.hasConstructorDefault) {
                        DataValue.UNFILLED
                    } else {
                        ordinaryDefault(field.type, DefaultInitializationContext(), fieldFindings, ValuePath.root.field(field.key))
                    }
            findings += fieldFindings.map { it.prepend(PathSegment.createField(name = field.key)) }
        }
        partial.dependentFields.forEach { field -> fields[field.owner.name] = DataValue.UNFILLED }
        findings +=
            InitializationDiagnostic(
                field = null,
                code = "incomplete_type_selection",
                message = "Initialization left fields that depend on unfinished type arguments unfilled.",
                relativePath = null,
            )
        return PreparedValue(content = PreparedContent.RecordWrapper(AuthoringRecord.of(selection, fields)), findings = findings)
    }

    private fun unavailable(
        request: ValuePreparationRequest,
        code: String,
        message: String,
    ): PreparedValue = unavailable(request, InitializationDiagnostic(field = null, code = code, message = message, relativePath = null))

    private fun unavailable(
        request: ValuePreparationRequest,
        diagnostic: InitializationDiagnostic,
    ): PreparedValue =
        PreparedValue(
            content =
                when (val target = request.target) {
                    is PreparationTarget.ValueWrapper -> {
                        PreparedContent.ValueWrapper(request.suppliedValue ?: DataValue.UNFILLED)
                    }

                    is PreparationTarget.RecordWrapper -> {
                        PreparedContent.RecordWrapper(AuthoringRecord.of(target.value, suppliedRecord(request).orEmpty()))
                    }

                    else -> {
                        unknownVariant(target)
                    }
                },
            findings = listOf(diagnostic),
        )

    private fun rejectUnknownFields(
        request: ValuePreparationRequest,
        supplied: Map<String, DataValue>,
        declared: Set<String>,
    ): PreparedValue? {
        val unknown =
            supplied.keys
                .filterNot(declared::contains)
                .sorted()
        if (unknown.isEmpty()) return null
        return unavailable(
            request,
            "unknown_field",
            "Initialization supplied undeclared fields: ${unknown.joinToString()}.",
        )
    }

    private fun suppliedRecord(request: ValuePreparationRequest): Map<String, DataValue>? =
        when (val value = request.suppliedValue) {
            null -> emptyMap()
            is DataValue.RecordWrapper -> value.value.fieldMap
            else -> null
        }

    private fun ordinaryDefault(
        use: TypeUse,
        context: DefaultInitializationContext,
        findings: MutableList<InitializationDiagnostic>,
        path: ValuePath,
    ): DataValue {
        when (context.enter(use)) {
            DefaultEntry.Recursive -> {
                context.unavailable = true
                findings +=
                    InitializationDiagnostic(
                        field = null,
                        code = "recursive_default_unavailable",
                        message = "A required recursive value of type $use has no finite ordinary default.",
                        relativePath = null,
                    )
                return DataValue.UNFILLED
            }

            DefaultEntry.DepthLimit -> {
                context.unavailable = true
                findings +=
                    InitializationDiagnostic(
                        field = null,
                        code = "default_depth_limit",
                        message = "The ordinary default exceeds the supported nesting depth.",
                        relativePath = null,
                    )
                return DataValue.UNFILLED
            }

            DefaultEntry.Ready -> {}
        }
        return try {
            when (use) {
                is TypeUse.NullableWrapper -> DataValue.NULL

                is TypeUse.ScalarWrapper -> use.value.authoredDefault()

                is TypeUse.NamedWrapper -> namedDefault(use.value, context, findings, path)

                // A function body has no ordinary default; the author writes it.
                is TypeUse.FunctionWrapper -> DataValue.UNFILLED

                else -> unknownVariant(use)
            }
        } finally {
            context.exit()
        }
    }

    private fun namedDefault(
        use: NamedTypeUse,
        context: DefaultInitializationContext,
        findings: MutableList<InitializationDiagnostic>,
        path: ValuePath,
    ): DataValue {
        val checked =
            when (val resolution = catalog.resolve(use.use)) {
                is Resolution.Invalid -> {
                    context.unavailable = true
                    return DataValue.UNFILLED
                }

                is Resolution.Ready -> {
                    resolution.value
                }
            }
        val payload =
            when (val representation = checked.schema.representation) {
                is ResolvedRepresentation.ScalarWrapper -> {
                    representation.value.kind.authoredDefault()
                }

                is ResolvedRepresentation.SequenceWrapper -> {
                    when (representation.value.kind) {
                        CollectionKind.LIST -> DataValue.listValue(emptyList())
                        CollectionKind.SET -> DataValue.setValue(emptyList())
                        else -> unknownVariant(representation.value.kind)
                    }
                }

                is ResolvedRepresentation.MappingWrapper -> {
                    DataValue.mapValue(emptyList())
                }

                is ResolvedRepresentation.LinkWrapper -> {
                    DataValue.UNFILLED
                }

                is ResolvedRepresentation.RecordWrapper -> {
                    checked.enumCases()?.let { cases -> return DataValue.named(use.member(cases.first()), DataValue.UNIT) }
                    if (!representation.isInstantiable()) return DataValue.UNFILLED
                    val prepared = prepareRecordFields(checked, emptyMap(), context, path)
                    findings += prepared.findings
                    DataValue.record(prepared.fields)
                }

                else -> {
                    unknownVariant(representation)
                }
            }
        return if (payload == DataValue.UNFILLED) payload else DataValue.named(use, payload)
    }

    private fun InitializationDiagnostic.atOwnField(): InitializationDiagnostic =
        if (relativePath != null || field == null) {
            this
        } else {
            copy(relativePath = ValuePath(segments = listOf(PathSegment.createField(name = requireNotNull(field).name))))
        }

    /** This finding, whose path starts at the prepared root, relative to the record at [holder] instead. */
    private fun InitializationDiagnostic.relativeTo(holder: ValuePath): InitializationDiagnostic =
        copy(relativePath = relativePath?.let { ValuePath(segments = it.segments.drop(holder.segments.size)) })

    private fun InitializationDiagnostic.prepend(segment: PathSegment): InitializationDiagnostic =
        copy(relativePath = ValuePath(segments = listOf(segment) + relativePath?.segments.orEmpty()))

    private fun completeSample(
        expected: TypeUse,
        value: DataValue,
    ): CompletenessResult? {
        val named = value as? DataValue.NamedWrapper
        if (named != null && named.actualType.use != expected) {
            if (!catalog.open(Position(expected, value, ValueLocation.of(PREPARED_ROOT))).readable) return null
            val actual = resolveNamed(named.actualType.use) ?: return null
            return actual.complete(value)
        }
        val checked =
            when (val resolution = catalog.resolve(expected)) {
                is Resolution.Invalid -> return null
                is Resolution.Ready -> resolution.value
            }
        return checked.complete(value)
    }

    private fun resolveNamed(use: TypeUse): CheckedType? {
        val named =
            when (use) {
                is TypeUse.NamedWrapper -> use
                is TypeUse.NullableWrapper -> use.value.value as? TypeUse.NamedWrapper
                is TypeUse.ScalarWrapper -> null
                is TypeUse.FunctionWrapper -> use.storedUse as TypeUse.NamedWrapper
                else -> unknownVariant(use)
            } ?: return null
        return when (val resolution = catalog.resolve(named)) {
            is Resolution.Invalid -> null
            is Resolution.Ready -> resolution.value
        }
    }
}

private sealed interface Presetting {
    data class Written(
        val supplied: DataValue?,
        val records: PresetRecords,
    ) : Presetting

    data class Refused(
        val finding: InitializationDiagnostic,
    ) : Presetting,
        PresetWalk
}

/**
 * The records presets pass through, those among them [made] from nothing on the way, and the presets [waiting] below
 * an empty abstract field, by that field, for the value its containing record's constructor default gives it.
 */
private class PresetRecords {
    val passed = linkedSetOf<ValuePath>()
    val made = linkedSetOf<ValuePath>()
    val waiting = linkedMapOf<ValuePath, MutableList<InputAnswer>>()
}

/** How far one preset got: refused, or reached its field with [root] holding every record made on the way. */
private sealed interface PresetWalk {
    data class Reached(
        val root: Position,
        val leaf: Position,
    ) : PresetWalk

    /**
     * The preset waits below the empty abstract [field] for the value its containing record's constructor default gives
     * it, with [root] holding every record made on the way there.
     */
    data class Waiting(
        val field: ValuePath,
        val root: Position,
    ) : PresetWalk
}

private fun presetRefused(
    code: String,
    message: String,
    where: ValuePath,
) = Presetting.Refused(InitializationDiagnostic(field = null, code = code, message = message, relativePath = where))

/** A preset below the abstract field at [field] that no stored value or constructor default gives a concrete value. */
private fun presetUnderAbstract(field: ValuePath) =
    presetRefused("preset_under_abstract_field", "The preset lies under an abstract field that nothing gives a concrete value.", field)

private fun presetUnreachable(path: ValuePath) =
    presetRefused("preset_unreachable", "The preset addresses no field of the prepared type.", path)

private data class RecordPreparation(
    val fields: Map<String, DataValue>,
    val findings: List<InitializationDiagnostic>,
)

private enum class DefaultEntry {
    Ready,
    Recursive,
    DepthLimit,
}

private class DefaultInitializationContext(
    val pending: Set<ValuePath> = emptySet(),
    val resuming: Boolean = false,
) {
    val deferred = linkedSetOf<ValuePath>()
    var unavailable = false

    /** The records presets were written into; each is prepared again by its own type, as a resumed value is. */
    val presetRecords = linkedSetOf<ValuePath>()

    /**
     * The records among [presetRecords] that held nothing before the presets; each takes the value its containing
     * record's constructor default gives its field as the base for what was written, when there is one.
     */
    val presetMade = linkedSetOf<ValuePath>()

    /** The presets waiting below each empty abstract field for the value its containing record's constructor default gives it. */
    val presetsWaiting = linkedMapOf<ValuePath, MutableList<InputAnswer>>()

    /** Takes over what writing presets found: the [records] they pass through or made, and the presets still waiting. */
    fun adopt(records: PresetRecords) {
        presetRecords += records.passed
        presetMade += records.made
        presetsWaiting += records.waiting
    }

    /** Whether the supplied value at [path] is prepared again by its type instead of kept as supplied. */
    fun rebuilds(path: ValuePath): Boolean = resuming || path in presetRecords

    private val stack = mutableListOf<TypeUse>()

    fun enter(use: TypeUse): DefaultEntry {
        if (stack.size >= MAX_DEFAULT_DEPTH) return DefaultEntry.DepthLimit
        if (use in stack) return DefaultEntry.Recursive
        if (use is TypeUse.NamedWrapper) {
            val previous = stack.filterIsInstance<TypeUse.NamedWrapper>().lastOrNull { it.value.definition == use.value.definition }
            if (previous != null && !previous.strictlyContains(use)) return DefaultEntry.Recursive
        }
        stack += use
        return DefaultEntry.Ready
    }

    fun exit() {
        stack.removeLast()
    }
}

private fun TypeUse.strictlyContains(candidate: TypeUse): Boolean = walk().drop(1).any { it == candidate }

private const val MAX_DEFAULT_DEPTH = 512

/** The resource a prepared value is walked on: it belongs to none yet, so its positions differ only by path. */
private val PREPARED_ROOT = ResourceId(value = "prepared")

fun ScalarKind.authoredDefault(): DataValue =
    when (this) {
        ScalarKind.UNIT -> DataValue.UNIT
        ScalarKind.BOOLEAN -> DataValue.BooleanWrapper(false)
        ScalarKind.TEXT -> DataValue.StringValueWrapper("")
        ScalarKind.BYTES -> DataValue.bytes(byteArrayOf())
        is ScalarKind.IntegerWrapper -> DataValue.integer(BigInteger.ZERO)
        is ScalarKind.FloatWrapper -> DataValue.FloatWrapper(0.0)
        ScalarKind.DECIMAL -> DataValue.DecimalWrapper("0")
        ScalarKind.DURATION -> DataValue.duration(kotlin.time.Duration.ZERO)
        ScalarKind.TIMESTAMP, ScalarKind.TYPE -> DataValue.UNFILLED
        else -> unknownVariant(this)
    }

/** This type without the nullable around it. */
private val TypeUse.withoutNull: TypeUse get() = if (this is TypeUse.NullableWrapper) value.value else this

private fun PreparedContent.portableValue(): DataValue =
    when (this) {
        is PreparedContent.ValueWrapper -> value
        is PreparedContent.RecordWrapper -> DataValue.RecordWrapper(record.payload)
        else -> unknownVariant(this)
    }

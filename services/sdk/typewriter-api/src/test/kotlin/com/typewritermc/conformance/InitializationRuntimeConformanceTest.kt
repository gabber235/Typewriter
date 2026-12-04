package com.typewritermc.conformance

import com.typewritermc.authoring.AppliedNativeArguments
import com.typewritermc.authoring.CaptureResult
import com.typewritermc.authoring.CompleteValue
import com.typewritermc.authoring.DefaultInitializationRuntime
import com.typewritermc.authoring.NativeConstructionPlan
import com.typewritermc.authoring.field
import com.typewritermc.authoring.fieldMap
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.authoring.validateStructure
import com.typewritermc.testkit.record
import com.typewritermc.types.FactoryNativeBindingRegistry
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingFactory
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.DefaultCheckedCatalog
import com.typewritermc.types.fields
import com.typewritermc.types.integer
import com.typewritermc.types.integerScalar
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.namedUse
import com.typewritermc.types.qualified
import com.typewritermc.types.record
import com.typewritermc.types.template
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import skirout.editor.v1.catalog.InputAnswer
import skirout.editor.v1.catalog.PreparationTarget
import skirout.editor.v1.catalog.PreparedContent
import skirout.editor.v1.catalog.PreparedValue
import skirout.editor.v1.catalog.ValuePreparationRequest
import skirout.editor.v1.diagnostic.InitializationDiagnostic
import skirout.editor.v1.diagnostic.StructuralResult
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.NativeBindingId
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeParameter
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValuePath
import kotlin.coroutines.Continuation
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.coroutines.startCoroutine
import skirout.kernel.v1.resource_id.ResourceId as SkirResourceId

val InitializationRuntimeConformanceTest by testSuite {
    val initializedUse = INITIALIZED_ID.namedUse(emptyList())

    val requiredOwner = FieldOwner(definition = INITIALIZED_ID, name = "required")

    /** A record with a required text field and a defaulted integer field whose default the constructor captures. */
    val initializedDefinition =
        TypeDefinition.partial(
            id = INITIALIZED_ID,
            representation =
                RepresentationTemplate.createRecord(
                    fields =
                        listOf(
                            FieldDeclaration.partial(owner = requiredOwner, type = ScalarKind.TEXT.template),
                            FieldDeclaration.partial(
                                owner = DEFAULTED_OWNER,
                                type = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).template,
                                hasConstructorDefault = true,
                            ),
                        ),
                    form = RecordForm.CONCRETE,
                ),
        )

    val abstractId = TypeDefinitionId.qualified("test", "AbstractInput")

    val concreteId = TypeDefinitionId.qualified("test", "ConcreteInput")

    val concreteValueOwner = FieldOwner(definition = concreteId, name = "value")

    val abstractOwnerId = TypeDefinitionId.qualified("test", "AbstractOwner")

    val abstractInputOwner = FieldOwner(definition = abstractOwnerId, name = "input")

    val childId = TypeDefinitionId.qualified("test", "Child")

    val childRequiredOwner = FieldOwner(definition = childId, name = "required")

    val parentId = TypeDefinitionId.qualified("test", "Parent")

    val parentChildOwner = FieldOwner(definition = parentId, name = "child")

    /** A record with a required text field and a defaulted integer field whose default the constructor captures. */
    val childDefinition =
        TypeDefinition.partial(
            id = childId,
            representation =
                RepresentationTemplate.createRecord(
                    fields =
                        listOf(
                            FieldDeclaration.partial(owner = childRequiredOwner, type = ScalarKind.TEXT.template),
                            FieldDeclaration.partial(
                                owner = CHILD_DEFAULT_OWNER,
                                type = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).template,
                                hasConstructorDefault = true,
                            ),
                        ),
                    form = RecordForm.CONCRETE,
                ),
        )

    /** A record whose one field holds a [childDefinition] record. */
    val parentDefinition =
        TypeDefinition.partial(
            id = parentId,
            representation =
                RepresentationTemplate.createRecord(
                    fields = listOf(FieldDeclaration.partial(owner = parentChildOwner, type = childId.template())),
                    form = RecordForm.CONCRETE,
                ),
        )

    val defaultingParentId = TypeDefinitionId.qualified("test", "DefaultingParent")

    val defaultingChildOwner = FieldOwner(definition = defaultingParentId, name = "child")

    /** A record whose constructor defaults its [childDefinition] field, as `child: Child = Child("from parent", 50)`. */
    val defaultingParentDefinition =
        TypeDefinition.partial(
            id = defaultingParentId,
            representation =
                RepresentationTemplate.createRecord(
                    fields =
                        listOf(
                            FieldDeclaration.partial(owner = defaultingChildOwner, type = childId.template(), hasConstructorDefault = true),
                        ),
                    form = RecordForm.CONCRETE,
                ),
        )

    val outerId = TypeDefinitionId.qualified("test", "Outer")

    /** A record whose one field holds a [defaultingParentDefinition] record, without a constructor default. */
    val outerDefinition =
        TypeDefinition.partial(
            id = outerId,
            representation =
                RepresentationTemplate.createRecord(
                    fields =
                        listOf(
                            FieldDeclaration.partial(
                                owner = FieldOwner(definition = outerId, name = "inner"),
                                type = defaultingParentId.template(),
                            ),
                        ),
                    form = RecordForm.CONCRETE,
                ),
        )

    val defaultingGeneration = CatalogGeneration(value = "presets into container defaults")

    /**
     * Prepares [outerDefinition] and [defaultingParentDefinition] records: the parent's constructor defaults its child
     * to `Child("from parent", 50)`, and the child's own type defaults `defaulted` to 7.
     */
    val defaultingRuntime =
        DefaultCheckedCatalog(defaultingGeneration, listOf(childDefinition, defaultingParentDefinition, outerDefinition)).let { catalog ->
            DefaultInitializationRuntime(
                catalog,
                FactoryNativeBindingRegistry(
                    catalog,
                    listOf(
                        PlanFactory(
                            SamplingPlan(
                                defaultingChildOwner,
                                DataValue.named(
                                    childId.namedUse(),
                                    DataValue.record(
                                        mapOf(
                                            "required" to DataValue.StringValueWrapper("from parent"),
                                            "defaulted" to DataValue.integer(java.math.BigInteger.valueOf(50)),
                                        ),
                                    ),
                                ),
                            ),
                            defaultingParentId,
                        ),
                        PlanFactory(SamplingPlan(CHILD_DEFAULT_OWNER, DataValue.integer(java.math.BigInteger.valueOf(7))), childId),
                    ),
                ),
            )
        }

    val shapeId = TypeDefinitionId.qualified("test", "Shape")

    val circleId = TypeDefinitionId.qualified("test", "Circle")

    val holderId = TypeDefinitionId.qualified("test", "Holder")

    val holderShapeOwner = FieldOwner(definition = holderId, name = "shape")

    /** A circle of [radius], a concrete [shapeId]. */
    val circle = { radius: Long ->
        DataValue.named(circleId.namedUse(), DataValue.record(mapOf("radius" to DataValue.integer(java.math.BigInteger.valueOf(radius)))))
    }

    /**
     * An abstract shape with one concrete case, a circle with a radius, and a holder whose constructor defaults its
     * abstract shape, as `shape: Shape = Circle(1)`.
     */
    val shapeDefinitions =
        listOf(
            TypeDefinition.partial(
                id = shapeId,
                representation = RepresentationTemplate.createRecord(fields = emptyList(), form = RecordForm.OPEN),
            ),
            TypeDefinition.partial(
                id = circleId,
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = circleId, name = "radius"),
                                    type = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).template,
                                ),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
                parents = listOf(shapeId.namedTemplate()),
            ),
            TypeDefinition.partial(
                id = holderId,
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(owner = holderShapeOwner, type = shapeId.template(), hasConstructorDefault = true),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
            ),
        )

    test("complete supplied values pass through without record synthesis") {
        val generation = CatalogGeneration(value = "complete supplied value")
        val catalog = DefaultCheckedCatalog(generation, emptyList())
        val supplied = DataValue.StringValueWrapper("authored")
        val prepared =
            DefaultInitializationRuntime(catalog, FactoryNativeBindingRegistry(catalog, emptyList())).prepareNow(
                ValuePreparationRequest(
                    catalog = generation,
                    target = PreparationTarget.ValueWrapper(ScalarKind.TEXT.use),
                    suppliedValue = supplied,
                    presets = emptyList(),
                ),
            )

        prepared.content shouldBe PreparedContent.ValueWrapper(supplied)
        prepared.findings shouldBe emptyList()
    }

    test("partial supplied record fields merge with captured constructor defaults") {
        val generation = CatalogGeneration(value = "partial supplied record")
        val catalog = DefaultCheckedCatalog(generation, listOf(initializedDefinition))
        val plan = SamplingPlan(DEFAULTED_OWNER, DataValue.integer(java.math.BigInteger.valueOf(3)))
        val runtime =
            DefaultInitializationRuntime(
                catalog,
                FactoryNativeBindingRegistry(catalog, listOf(PlanFactory(plan))),
            )

        val prepared =
            runtime.prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(initializedUse),
                    mapOf("required" to DataValue.StringValueWrapper("authored")),
                ),
            )

        plan.sampled.getValue(requiredOwner).value shouldBe DataValue.StringValueWrapper("authored")
        prepared.record.fieldMap shouldBe
            mapOf(
                "required" to DataValue.StringValueWrapper("authored"),
                "defaulted" to DataValue.integer(java.math.BigInteger.valueOf(3)),
            )
        prepared.findings shouldBe emptyList()
    }

    val pendingId = TypeDefinitionId.qualified("test", "PendingConfiguration")
    val pendingParameter = ParameterKey(owner = pendingId, index = 0)
    val pendingDefaulted = FieldOwner(definition = pendingId, name = "defaulted")
    val pendingGeneration = CatalogGeneration(value = "pending initialization catalog")
    val pendingCatalog =
        DefaultCheckedCatalog(
            pendingGeneration,
            listOf(
                TypeDefinition.partial(
                    id = pendingId,
                    parameters = listOf(TypeParameter.partial(key = pendingParameter, name = "T")),
                    representation =
                        RepresentationTemplate.createRecord(
                            fields =
                                listOf(
                                    FieldDeclaration.partial(
                                        owner = FieldOwner(definition = pendingId, name = "independent"),
                                        type = ScalarKind.TEXT.template,
                                    ),
                                    FieldDeclaration.partial(
                                        owner = pendingDefaulted,
                                        type = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).template,
                                        hasConstructorDefault = true,
                                    ),
                                    FieldDeclaration.partial(
                                        owner = FieldOwner(definition = pendingId, name = "dependent"),
                                        type = pendingParameter.template,
                                    ),
                                ),
                            form = RecordForm.CONCRETE,
                        ),
                ),
            ),
        )
    val pendingSelection = TypeSelection.of(pendingId)
    val pendingPlan = SamplingPlan(pendingDefaulted)
    val pendingRuntime =
        DefaultInitializationRuntime(
            pendingCatalog,
            FactoryNativeBindingRegistry(pendingCatalog, listOf(PlanFactory(pendingPlan, pendingId))),
        )

    test("pending generic creation fills every field it knows without its type argument and leaves the rest unfilled") {
        val prepared = pendingRuntime.prepareNow(recordRequest(pendingGeneration, pendingSelection, emptyMap()))

        prepared.record shouldBe
            AuthoringRecord.of(
                pendingSelection,
                mapOf(
                    "independent" to DataValue.StringValueWrapper(""),
                    "defaulted" to DataValue.UNFILLED,
                    "dependent" to DataValue.UNFILLED,
                ),
            )
        prepared.record.validateStructure(SkirResourceId(value = "prepared"), pendingCatalog) shouldBe StructuralResult.VALID
        prepared.findings.map(InitializationDiagnostic::code) shouldBe listOf("incomplete_type_selection")
        pendingPlan.calls shouldBe 0
    }

    test("pending generic creation keeps a supplied field whose type depends on the missing argument and reports it") {
        val prepared =
            pendingRuntime.prepareNow(
                recordRequest(
                    pendingGeneration,
                    pendingSelection,
                    mapOf("dependent" to DataValue.StringValueWrapper("unchecked")),
                ),
            )

        prepared.record.fieldMap shouldBe mapOf("dependent" to DataValue.StringValueWrapper("unchecked"))
        prepared.findings.map(InitializationDiagnostic::code) shouldBe listOf("dependent_field_type_unavailable")
    }

    test("a preset into a pending generic creation is refused, because its type is not complete yet") {
        val prepared =
            pendingRuntime.prepareNow(
                recordRequest(
                    pendingGeneration,
                    pendingSelection,
                    emptyMap(),
                    listOf(InputAnswer(path = ValuePath.root.field("independent"), value = DataValue.StringValueWrapper("preset"))),
                ),
            )

        prepared.record.fieldMap shouldBe emptyMap()
        prepared.findings.map { it.code to it.relativePath } shouldBe listOf("preset_unreachable" to ValuePath.root.field("independent"))
    }

    test("creation keeps a supplied field the type does not declare and reports it as unknown") {
        val prepared =
            pendingRuntime.prepareNow(
                recordRequest(
                    pendingGeneration,
                    pendingSelection,
                    mapOf("unknown" to DataValue.BooleanWrapper(true)),
                ),
            )

        prepared.record.fieldMap shouldBe mapOf("unknown" to DataValue.BooleanWrapper(true))
        prepared.findings.map(InitializationDiagnostic::code) shouldBe listOf("unknown_field")
    }

    test("a preparation request for another catalog generation is unavailable") {
        val prepared =
            DefaultInitializationRuntime(
                pendingCatalog,
                FactoryNativeBindingRegistry(pendingCatalog, emptyList()),
            ).prepareNow(recordRequest(CatalogGeneration(value = "other"), pendingSelection, emptyMap()))

        prepared.findings.map { it.code to it.message } shouldBe
            listOf("catalog_generation_mismatch" to "The initialization request uses a different catalog generation.")
    }

    test("record preparation refuses a supplied value that is not a record") {
        val prepared =
            DefaultInitializationRuntime(
                pendingCatalog,
                FactoryNativeBindingRegistry(pendingCatalog, emptyList()),
            ).prepareNow(
                recordRequest(
                    pendingGeneration,
                    pendingSelection,
                    emptyMap(),
                ).copy(suppliedValue = DataValue.StringValueWrapper("text")),
            )

        prepared.findings.map { it.code to it.message } shouldBe
            listOf("invalid_supplied_value" to "Record preparation requires a record value.")
    }

    test("record preparation refuses a selection of an undeclared type") {
        val prepared =
            DefaultInitializationRuntime(
                pendingCatalog,
                FactoryNativeBindingRegistry(pendingCatalog, emptyList()),
            ).prepareNow(
                recordRequest(
                    pendingGeneration,
                    TypeSelection.of(TypeDefinitionId.qualified("test", "Undeclared").namedUse()),
                    emptyMap(),
                ),
            )

        prepared.findings.map { it.code to it.message } shouldBe listOf("invalid_type_selection" to "unknown_definition")
    }

    test("an invalid supplied constructor input blocks sampling and is reported at its field") {
        val generation = CatalogGeneration(value = "mismatched input catalog")
        val catalog = DefaultCheckedCatalog(generation, listOf(initializedDefinition))
        val plan = SamplingPlan(DEFAULTED_OWNER, DataValue.integer(java.math.BigInteger.valueOf(3)))
        val prepared =
            DefaultInitializationRuntime(catalog, FactoryNativeBindingRegistry(catalog, listOf(PlanFactory(plan))))
                .prepareNow(
                    recordRequest(
                        generation,
                        TypeSelection.of(initializedUse),
                        mapOf("required" to DataValue.BooleanWrapper(true)),
                    ),
                )

        plan.sampled shouldBe emptyMap()
        prepared.findings.map { Triple(it.code, it.field, it.relativePath) } shouldBe
            listOf(Triple("wrong_scalar", requiredOwner, ValuePath.root.field("required")))
        prepared.findings.single().message shouldBe "A constructor input is invalid, so omitted defaults cannot be evaluated."
    }

    test("an ordinary default nested deeper than the supported depth stops with a finding instead of overflowing") {
        val generation = CatalogGeneration(value = "deep defaults")
        val levels = (0..520).map { TypeDefinitionId.qualified("test", "Level$it") }
        val catalog =
            DefaultCheckedCatalog(
                generation,
                levels.mapIndexed { index, id ->
                    val type = levels.getOrNull(index + 1)?.template() ?: ScalarKind.TEXT.template
                    TypeDefinition.partial(
                        id = id,
                        representation =
                            RepresentationTemplate.createRecord(
                                fields = listOf(FieldDeclaration.partial(owner = FieldOwner(definition = id, name = "next"), type = type)),
                                form = RecordForm.CONCRETE,
                            ),
                    )
                },
            )

        val prepared =
            DefaultInitializationRuntime(catalog, FactoryNativeBindingRegistry(catalog, emptyList()))
                .prepareNow(recordRequest(generation, TypeSelection.of(levels.first().namedUse()), emptyMap()))

        prepared.findings.map { it.code to it.message } shouldBe
            listOf("default_depth_limit" to "The ordinary default exceeds the supported nesting depth.")
    }

    test("complete creation samples the constructor with authored defaults and keeps only the defaults it captured") {
        val generation = CatalogGeneration(value = "initialization catalog")
        val catalog = DefaultCheckedCatalog(generation, listOf(initializedDefinition))
        val plan = SamplingPlan(DEFAULTED_OWNER, DataValue.integer(java.math.BigInteger.valueOf(3)))
        val bindings = FactoryNativeBindingRegistry(catalog, listOf(PlanFactory(plan)))
        val runtime = DefaultInitializationRuntime(catalog, bindings)

        val prepared =
            runBlocking {
                runtime.prepare(
                    recordRequest(
                        generation,
                        TypeSelection.of(initializedUse),
                        emptyMap(),
                    ),
                )
            }

        plan.sampled.getValue(requiredOwner).value shouldBe DataValue.StringValueWrapper("")
        prepared.record.fieldMap shouldBe
            mapOf(
                "required" to DataValue.StringValueWrapper(""),
                "defaulted" to DataValue.integer(java.math.BigInteger.valueOf(3)),
            )
        prepared.findings shouldBe emptyList()
    }

    test("failed constructor sampling keeps declared defaults unfinished") {
        val generation = CatalogGeneration(value = "failed initialization catalog")
        val catalog = DefaultCheckedCatalog(generation, listOf(initializedDefinition))
        val diagnostic =
            InitializationDiagnostic(
                field = DEFAULTED_OWNER,
                code = "constructor_failed",
                message = "The constructor failed.",
                relativePath = null,
            )
        val bindings = FactoryNativeBindingRegistry(catalog, listOf(PlanFactory(SamplingPlan(DEFAULTED_OWNER, failure = diagnostic))))

        val prepared =
            runBlocking {
                DefaultInitializationRuntime(catalog, bindings).prepare(
                    recordRequest(
                        generation,
                        TypeSelection.of(initializedUse),
                        emptyMap(),
                    ),
                )
            }

        prepared.record.fieldMap.getValue("required") shouldBe DataValue.StringValueWrapper("")
        prepared.record.fieldMap.getValue("defaulted") shouldBe DataValue.UNFILLED
        prepared.findings shouldBe
            listOf(
                diagnostic.copy(relativePath = ValuePath.root.field("defaulted")),
            )
    }

    test("missing abstract constructor inputs stay unfinished and block dependent defaults") {
        val generation = CatalogGeneration(value = "abstract sample catalog")
        val abstractDefinition =
            TypeDefinition.partial(
                id = abstractId,
                representation = RepresentationTemplate.createRecord(fields = emptyList(), form = RecordForm.OPEN),
            )
        val concreteDefinition =
            TypeDefinition.partial(
                id = concreteId,
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(owner = concreteValueOwner, type = ScalarKind.TEXT.template),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
                parents = listOf(abstractId.namedTemplate()),
            )
        val ownerDefinition =
            TypeDefinition.partial(
                id = abstractOwnerId,
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(owner = abstractInputOwner, type = abstractId.template()),
                                FieldDeclaration.partial(
                                    owner = ABSTRACT_DEFAULT_OWNER,
                                    type = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).template,
                                    hasConstructorDefault = true,
                                ),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
            )
        val catalog = DefaultCheckedCatalog(generation, listOf(abstractDefinition, concreteDefinition, ownerDefinition))
        val plan = SamplingPlan(ABSTRACT_DEFAULT_OWNER, DataValue.integer(java.math.BigInteger.valueOf(11)))
        val bindings = FactoryNativeBindingRegistry(catalog, listOf(PlanFactory(plan, abstractOwnerId)))

        val prepared =
            runBlocking {
                DefaultInitializationRuntime(catalog, bindings).prepare(
                    recordRequest(
                        generation,
                        TypeSelection.of(abstractOwnerId.namedUse()),
                        emptyMap(),
                    ),
                )
            }

        plan.sampled shouldBe emptyMap()
        prepared.record.fieldMap.getValue("input") shouldBe DataValue.UNFILLED
        prepared.record.fieldMap.getValue("defaulted") shouldBe DataValue.UNFILLED
        prepared.findings.map(InitializationDiagnostic::code) shouldBe listOf("unfinished_constructor_input")
        prepared.findings
            .single()
            .relativePath
            ?.segments shouldBe listOf(PathSegment.createField(name = "input"))
    }

    test("a preset below an abstract field inside an empty record lands in the value the outer default gives that record") {
        val generation = CatalogGeneration(value = "preset below an outer default")
        val rootId = TypeDefinitionId.qualified("test", "HolderRoot")
        val rootHolderOwner = FieldOwner(definition = rootId, name = "holder")
        val catalog =
            DefaultCheckedCatalog(
                generation,
                shapeDefinitions +
                    TypeDefinition.partial(
                        id = rootId,
                        representation =
                            RepresentationTemplate.createRecord(
                                fields =
                                    listOf(
                                        FieldDeclaration.partial(
                                            owner = rootHolderOwner,
                                            type = holderId.template(),
                                            hasConstructorDefault = true,
                                        ),
                                    ),
                                form = RecordForm.CONCRETE,
                            ),
                    ),
            )
        val bindings =
            FactoryNativeBindingRegistry(
                catalog,
                listOf(
                    PlanFactory(
                        SamplingPlan(
                            rootHolderOwner,
                            DataValue.named(
                                holderId.namedUse(),
                                DataValue.record(
                                    mapOf("shape" to circle(9)),
                                ),
                            ),
                        ),
                        rootId,
                    ),
                    PlanFactory(SamplingPlan(holderShapeOwner, circle(1)), holderId),
                ),
            )

        val prepared =
            DefaultInitializationRuntime(catalog, bindings).prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(rootId.namedUse()),
                    emptyMap(),
                    listOf(
                        InputAnswer(
                            path =
                                ValuePath.root
                                    .field("holder")
                                    .field("shape")
                                    .field("radius"),
                            value = DataValue.integer(java.math.BigInteger.valueOf(5)),
                        ),
                    ),
                ),
            )

        prepared.findings shouldBe emptyList()
        prepared.record.fieldMap.getValue("holder") shouldBe
            DataValue.named(holderId.namedUse(), DataValue.record(mapOf("shape" to circle(5))))
    }

    test("a preset below an abstract field inside an empty record whose outer default waits lands in the inner default") {
        val generation = CatalogGeneration(value = "preset below a waiting outer default")
        val rootId = TypeDefinitionId.qualified("test", "WaitingHolderRoot")
        val rootHolderOwner = FieldOwner(definition = rootId, name = "holder")
        val outerPlan = SamplingPlan(rootHolderOwner)
        val catalog =
            DefaultCheckedCatalog(
                generation,
                shapeDefinitions +
                    listOf(
                        TypeDefinition.partial(
                            id = abstractId,
                            representation = RepresentationTemplate.createRecord(fields = emptyList(), form = RecordForm.OPEN),
                        ),
                        TypeDefinition.partial(
                            id = rootId,
                            representation =
                                RepresentationTemplate.createRecord(
                                    fields =
                                        listOf(
                                            FieldDeclaration.partial(
                                                owner = FieldOwner(definition = rootId, name = "input"),
                                                type = abstractId.template(),
                                            ),
                                            FieldDeclaration.partial(
                                                owner = rootHolderOwner,
                                                type = holderId.template(),
                                                hasConstructorDefault = true,
                                            ),
                                        ),
                                    form = RecordForm.CONCRETE,
                                ),
                        ),
                    ),
            )
        val bindings =
            FactoryNativeBindingRegistry(
                catalog,
                listOf(PlanFactory(outerPlan, rootId), PlanFactory(SamplingPlan(holderShapeOwner, circle(1)), holderId)),
            )

        val prepared =
            DefaultInitializationRuntime(catalog, bindings).prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(rootId.namedUse()),
                    emptyMap(),
                    listOf(
                        InputAnswer(
                            path =
                                ValuePath.root
                                    .field("holder")
                                    .field("shape")
                                    .field("radius"),
                            value = DataValue.integer(java.math.BigInteger.valueOf(5)),
                        ),
                    ),
                ),
            )

        outerPlan.calls shouldBe 0
        prepared.record.fieldMap.getValue("holder") shouldBe
            DataValue.named(holderId.namedUse(), DataValue.record(mapOf("shape" to circle(5))))
    }

    test("a preset below an abstract field whose constructor default waits for an unfinished input is refused") {
        val generation = CatalogGeneration(value = "preset below a waiting abstract default")
        val rootId = TypeDefinitionId.qualified("test", "WaitingShapeRoot")
        val rootShapeOwner = FieldOwner(definition = rootId, name = "shape")
        val catalog =
            DefaultCheckedCatalog(
                generation,
                shapeDefinitions +
                    listOf(
                        TypeDefinition.partial(
                            id = abstractId,
                            representation = RepresentationTemplate.createRecord(fields = emptyList(), form = RecordForm.OPEN),
                        ),
                        TypeDefinition.partial(
                            id = rootId,
                            representation =
                                RepresentationTemplate.createRecord(
                                    fields =
                                        listOf(
                                            FieldDeclaration.partial(
                                                owner = FieldOwner(definition = rootId, name = "input"),
                                                type = abstractId.template(),
                                            ),
                                            FieldDeclaration.partial(
                                                owner = rootShapeOwner,
                                                type = shapeId.template(),
                                                hasConstructorDefault = true,
                                            ),
                                        ),
                                    form = RecordForm.CONCRETE,
                                ),
                        ),
                    ),
            )

        val prepared =
            DefaultInitializationRuntime(
                catalog,
                FactoryNativeBindingRegistry(catalog, listOf(PlanFactory(SamplingPlan(rootShapeOwner, circle(1)), rootId))),
            ).prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(rootId.namedUse()),
                    emptyMap(),
                    listOf(
                        InputAnswer(
                            path = ValuePath.root.field("shape").field("radius"),
                            value = DataValue.integer(java.math.BigInteger.valueOf(5)),
                        ),
                    ),
                ),
            )

        prepared.findings
            .filter { it.code == "preset_under_abstract_field" }
            .map { it.message to it.relativePath } shouldBe
            listOf("The preset lies under an abstract field that nothing gives a concrete value." to ValuePath.root.field("shape"))
    }

    test("a preset from the root through an existing list item builds only the empty record and keeps the rest") {
        val generation = CatalogGeneration(value = "preset through an existing item")
        val stageId = TypeDefinitionId.qualified("test", "Stage")
        val stagesId = TypeDefinitionId.qualified("test", "Stages")
        val questId = TypeDefinitionId.qualified("test", "Quest")
        val catalog =
            DefaultCheckedCatalog(
                generation,
                listOf(
                    childDefinition,
                    TypeDefinition.partial(
                        id = stageId,
                        representation =
                            RepresentationTemplate.createRecord(
                                fields =
                                    listOf(
                                        FieldDeclaration.partial(
                                            owner = FieldOwner(definition = stageId, name = "name"),
                                            type = ScalarKind.TEXT.template,
                                        ),
                                        FieldDeclaration.partial(
                                            owner = FieldOwner(definition = stageId, name = "reward"),
                                            type = childId.template(),
                                        ),
                                    ),
                                form = RecordForm.CONCRETE,
                            ),
                    ),
                    TypeDefinition.partial(
                        id = stagesId,
                        representation = RepresentationTemplate.createSequence(item = stageId.template(), kind = CollectionKind.LIST),
                    ),
                    TypeDefinition.partial(
                        id = questId,
                        representation =
                            RepresentationTemplate.createRecord(
                                fields =
                                    listOf(
                                        FieldDeclaration.partial(
                                            owner = FieldOwner(definition = questId, name = "stages"),
                                            type = stagesId.template(),
                                        ),
                                    ),
                                form = RecordForm.CONCRETE,
                            ),
                    ),
                ),
            )
        val bindings =
            FactoryNativeBindingRegistry(
                catalog,
                listOf(PlanFactory(SamplingPlan(CHILD_DEFAULT_OWNER, DataValue.integer(java.math.BigInteger.valueOf(7))), childId)),
            )
        val first = ItemId(value = "first")
        val second = ItemId(value = "second")
        val stage = { name: String, reward: DataValue ->
            DataValue.named(stageId.namedUse(), DataValue.record(mapOf("name" to DataValue.StringValueWrapper(name), "reward" to reward)))
        }
        val kept =
            stage(
                "second",
                DataValue.named(
                    childId.namedUse(),
                    DataValue.record(
                        mapOf(
                            "required" to DataValue.StringValueWrapper("kept"),
                            "defaulted" to DataValue.integer(java.math.BigInteger.valueOf(3)),
                        ),
                    ),
                ),
            )

        val prepared =
            DefaultInitializationRuntime(catalog, bindings).prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(questId.namedUse()),
                    mapOf(
                        "stages" to
                            DataValue.named(
                                stagesId.namedUse(),
                                DataValue.listValue(
                                    listOf(
                                        ListItem(id = first, value = stage("first", DataValue.UNFILLED)),
                                        ListItem(id = second, value = kept),
                                    ),
                                ),
                            ),
                    ),
                    listOf(
                        InputAnswer(
                            path =
                                ValuePath(
                                    segments =
                                        listOf(
                                            PathSegment.createField(name = "stages"),
                                            PathSegment.createItem(id = first),
                                            PathSegment.createField(name = "reward"),
                                            PathSegment.createField(name = "required"),
                                        ),
                                ),
                            value = DataValue.StringValueWrapper("preset"),
                        ),
                    ),
                ),
            )

        prepared.findings shouldBe emptyList()
        prepared.record.fieldMap.getValue("stages") shouldBe
            DataValue.named(
                stagesId.namedUse(),
                DataValue.listValue(
                    listOf(
                        ListItem(
                            id = first,
                            value =
                                stage(
                                    "first",
                                    DataValue.named(
                                        childId.namedUse(),
                                        DataValue.record(
                                            mapOf(
                                                "required" to DataValue.StringValueWrapper("preset"),
                                                "defaulted" to DataValue.integer(java.math.BigInteger.valueOf(7)),
                                            ),
                                        ),
                                    ),
                                ),
                        ),
                        ListItem(id = second, value = kept),
                    ),
                ),
            )
    }

    test("a preset below an abstract field that no stored value or constructor default fills is refused") {
        val generation = CatalogGeneration(value = "preset under an unfilled abstract field")
        val catalog =
            DefaultCheckedCatalog(
                generation,
                listOf(
                    TypeDefinition.partial(
                        id = abstractId,
                        representation = RepresentationTemplate.createRecord(fields = emptyList(), form = RecordForm.OPEN),
                    ),
                    TypeDefinition.partial(
                        id = concreteId,
                        representation =
                            RepresentationTemplate.createRecord(
                                fields = listOf(FieldDeclaration.partial(owner = concreteValueOwner, type = ScalarKind.TEXT.template)),
                                form = RecordForm.CONCRETE,
                            ),
                        parents = listOf(abstractId.namedTemplate()),
                    ),
                    TypeDefinition.partial(
                        id = abstractOwnerId,
                        representation =
                            RepresentationTemplate.createRecord(
                                fields = listOf(FieldDeclaration.partial(owner = abstractInputOwner, type = abstractId.template())),
                                form = RecordForm.CONCRETE,
                            ),
                    ),
                ),
            )

        val prepared =
            DefaultInitializationRuntime(catalog, FactoryNativeBindingRegistry(catalog, emptyList())).prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(abstractOwnerId.namedUse()),
                    emptyMap(),
                    listOf(
                        InputAnswer(path = ValuePath.root.field("input").field("value"), value = DataValue.StringValueWrapper("preset")),
                    ),
                ),
            )

        prepared.findings.map { Triple(it.code, it.message, it.relativePath) } shouldBe
            listOf(
                Triple(
                    "preset_under_abstract_field",
                    "The preset lies under an abstract field that nothing gives a concrete value.",
                    ValuePath.root.field("input"),
                ),
            )
    }

    test("nested records include captured Kotlin defaults") {
        val generation = CatalogGeneration(value = "nested default catalog")
        val catalog = DefaultCheckedCatalog(generation, listOf(childDefinition, parentDefinition))
        val plan = SamplingPlan(CHILD_DEFAULT_OWNER, DataValue.integer(java.math.BigInteger.valueOf(7)))
        val bindings = FactoryNativeBindingRegistry(catalog, listOf(PlanFactory(plan, childId)))

        val prepared =
            runBlocking {
                DefaultInitializationRuntime(catalog, bindings).prepare(
                    recordRequest(
                        generation,
                        TypeSelection.of(parentId.namedUse()),
                        emptyMap(),
                    ),
                )
            }

        prepared.record.fieldMap.getValue("child") shouldBe
            DataValue.named(
                childId.namedUse(),
                DataValue.record(
                    mapOf(
                        "required" to DataValue.StringValueWrapper(""),
                        "defaulted" to DataValue.integer(java.math.BigInteger.valueOf(7)),
                    ),
                ),
            )
    }

    test("a preset into a nested record feeds that record's constructor defaults, which see the preset as an input") {
        val generation = CatalogGeneration(value = "preset constructor inputs")
        val catalog = DefaultCheckedCatalog(generation, listOf(childDefinition, parentDefinition))
        val plan = SamplingPlan(CHILD_DEFAULT_OWNER, DataValue.integer(java.math.BigInteger.valueOf(7)))

        val prepared =
            DefaultInitializationRuntime(catalog, FactoryNativeBindingRegistry(catalog, listOf(PlanFactory(plan, childId)))).prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(parentId.namedUse()),
                    emptyMap(),
                    listOf(
                        InputAnswer(path = ValuePath.root.field("child").field("required"), value = DataValue.StringValueWrapper("preset")),
                    ),
                ),
            )

        plan.sampled.getValue(childRequiredOwner).value shouldBe DataValue.StringValueWrapper("preset")
        prepared.record.fieldMap.getValue("child") shouldBe
            DataValue.named(
                childId.namedUse(),
                DataValue.record(
                    mapOf(
                        "required" to DataValue.StringValueWrapper("preset"),
                        "defaulted" to DataValue.integer(java.math.BigInteger.valueOf(7)),
                    ),
                ),
            )
        prepared.findings shouldBe emptyList()
    }

    test("a preset under an empty field lands in the value its record's constructor default gives that field") {
        val prepared =
            defaultingRuntime.prepareNow(
                recordRequest(
                    defaultingGeneration,
                    TypeSelection.of(defaultingParentId.namedUse()),
                    emptyMap(),
                    listOf(
                        InputAnswer(path = ValuePath.root.field("child").field("required"), value = DataValue.StringValueWrapper("preset")),
                    ),
                ),
            )

        prepared.findings shouldBe emptyList()
        prepared.record.fieldMap.getValue("child") shouldBe
            DataValue.named(
                childId.namedUse(),
                DataValue.record(
                    mapOf(
                        "required" to DataValue.StringValueWrapper("preset"),
                        "defaulted" to DataValue.integer(java.math.BigInteger.valueOf(50)),
                    ),
                ),
            )
    }

    test("a preset two empty records deep lands in the constructor default of the record that holds the deeper one") {
        val prepared =
            defaultingRuntime.prepareNow(
                recordRequest(
                    defaultingGeneration,
                    TypeSelection.of(outerId.namedUse()),
                    emptyMap(),
                    listOf(
                        InputAnswer(
                            path =
                                ValuePath.root
                                    .field("inner")
                                    .field("child")
                                    .field("required"),
                            value = DataValue.StringValueWrapper("preset"),
                        ),
                    ),
                ),
            )

        prepared.findings shouldBe emptyList()
        prepared.record.fieldMap.getValue("inner") shouldBe
            DataValue.named(
                defaultingParentId.namedUse(),
                DataValue.record(
                    mapOf(
                        "child" to
                            DataValue.named(
                                childId.namedUse(),
                                DataValue.record(
                                    mapOf(
                                        "required" to DataValue.StringValueWrapper("preset"),
                                        "defaulted" to DataValue.integer(java.math.BigInteger.valueOf(50)),
                                    ),
                                ),
                            ),
                    ),
                ),
            )
    }

    test("a preset under a field whose constructor default waits for an unfinished input takes the field type's defaults") {
        val generation = CatalogGeneration(value = "preset under a waiting container default")
        val waitingId = TypeDefinitionId.qualified("test", "WaitingParent")
        val waitingChildOwner = FieldOwner(definition = waitingId, name = "child")
        val catalog =
            DefaultCheckedCatalog(
                generation,
                listOf(
                    childDefinition,
                    TypeDefinition.partial(
                        id = abstractId,
                        representation = RepresentationTemplate.createRecord(fields = emptyList(), form = RecordForm.OPEN),
                    ),
                    TypeDefinition.partial(
                        id = waitingId,
                        representation =
                            RepresentationTemplate.createRecord(
                                fields =
                                    listOf(
                                        FieldDeclaration.partial(
                                            owner = FieldOwner(definition = waitingId, name = "input"),
                                            type = abstractId.template(),
                                        ),
                                        FieldDeclaration.partial(
                                            owner = waitingChildOwner,
                                            type = childId.template(),
                                            hasConstructorDefault = true,
                                        ),
                                    ),
                                form = RecordForm.CONCRETE,
                            ),
                    ),
                ),
            )
        val containerPlan = SamplingPlan(waitingChildOwner)
        val bindings =
            FactoryNativeBindingRegistry(
                catalog,
                listOf(
                    PlanFactory(containerPlan, waitingId),
                    PlanFactory(SamplingPlan(CHILD_DEFAULT_OWNER, DataValue.integer(java.math.BigInteger.valueOf(7))), childId),
                ),
            )

        val prepared =
            DefaultInitializationRuntime(catalog, bindings).prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(waitingId.namedUse()),
                    emptyMap(),
                    listOf(
                        InputAnswer(path = ValuePath.root.field("child").field("required"), value = DataValue.StringValueWrapper("preset")),
                    ),
                ),
            )

        containerPlan.calls shouldBe 0
        prepared.record.fieldMap.getValue("child") shouldBe
            DataValue.named(
                childId.namedUse(),
                DataValue.record(
                    mapOf(
                        "required" to DataValue.StringValueWrapper("preset"),
                        "defaulted" to DataValue.integer(java.math.BigInteger.valueOf(7)),
                    ),
                ),
            )
    }

    test("nested initialization findings retain each occurrence path") {
        val generation = CatalogGeneration(value = "nested finding paths")
        val styleId = TypeDefinitionId.qualified("test", "DiagnosticStyle")
        val themeId = TypeDefinitionId.qualified("test", "DiagnosticTheme")
        val seed = FieldOwner(definition = styleId, name = "seed")
        val style =
            TypeDefinition.partial(
                id = styleId,
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(owner = seed, type = ScalarKind.TEXT.template, hasConstructorDefault = true),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
            )
        val theme =
            TypeDefinition.partial(
                id = themeId,
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = themeId, name = "styleA"),
                                    type = styleId.template(),
                                ),
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = themeId, name = "styleB"),
                                    type = styleId.template(),
                                ),
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = themeId, name = "label"),
                                    type = ScalarKind.TEXT.template,
                                ),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
            )
        val catalog = DefaultCheckedCatalog(generation, listOf(style, theme))
        val diagnostic =
            InitializationDiagnostic(
                field = seed,
                code = "native_default_capture_failed",
                message = "Seed capture failed.",
                relativePath = null,
            )
        val plan = SamplingPlan(seed, failure = diagnostic)
        val bindings = FactoryNativeBindingRegistry(catalog, listOf(PlanFactory(plan, styleId)))

        val prepared =
            DefaultInitializationRuntime(catalog, bindings).prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(themeId.namedUse()),
                    mapOf("label" to DataValue.StringValueWrapper("supplied")),
                ),
            )

        prepared.record.fieldMap.getValue("label") shouldBe DataValue.StringValueWrapper("supplied")
        prepared.findings shouldBe
            listOf(
                diagnostic.copy(relativePath = ValuePath.root.field("styleA").field("seed")),
                diagnostic.copy(relativePath = ValuePath.root.field("styleB").field("seed")),
            )
    }

    test("required recursive defaults terminate with located findings") {
        val generation = CatalogGeneration(value = "recursive initialization")
        val directId = TypeDefinitionId.qualified("test", "RequiredRecursive")
        val direct =
            TypeDefinition.partial(
                id = directId,
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = directId, name = "next"),
                                    type = directId.template(),
                                ),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
            )
        val catalog = DefaultCheckedCatalog(generation, listOf(direct))

        val prepared =
            DefaultInitializationRuntime(catalog, FactoryNativeBindingRegistry(catalog, emptyList())).prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(directId.namedUse()),
                    emptyMap(),
                ),
            )

        prepared.findings.map(InitializationDiagnostic::code) shouldBe listOf("recursive_default_unavailable")
        prepared.findings
            .single()
            .relativePath
            ?.segments shouldBe
            listOf(PathSegment.createField(name = "next"), PathSegment.createField(name = "next"))
    }

    test("nonregular recursive defaults reject expanding applications") {
        val generation = CatalogGeneration(value = "nonregular recursive initialization")
        val growId = TypeDefinitionId.qualified("test", "Grow")
        val parameter = ParameterKey(owner = growId, index = 0)
        val grow =
            TypeDefinition.partial(
                id = growId,
                parameters = listOf(TypeParameter.partial(key = parameter, name = "T")),
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = growId, name = "next"),
                                    type =
                                        growId.template(
                                            listOf(
                                                StandardTypes.list.template(listOf(parameter.template)),
                                            ),
                                        ),
                                ),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
            )
        val catalog = DefaultCheckedCatalog(generation, StandardTypes.definitions + grow)

        val prepared =
            DefaultInitializationRuntime(catalog, FactoryNativeBindingRegistry(catalog, emptyList())).prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(growId.namedUse(listOf(ScalarKind.TEXT.use))),
                    emptyMap(),
                ),
            )

        prepared.findings.map(InitializationDiagnostic::code) shouldBe listOf("recursive_default_unavailable")
        prepared.findings
            .single()
            .relativePath
            ?.segments shouldBe
            listOf(PathSegment.createField(name = "next"), PathSegment.createField(name = "next"))
    }

    test("abstract recursive input remains unselected without evaluating concrete forms") {
        val generation = CatalogGeneration(value = "abstract recursive initialization")
        val nodeId = TypeDefinitionId.qualified("test", "RecursiveNode")
        val branchId = TypeDefinitionId.qualified("test", "RecursiveBranch")
        val ownerId = TypeDefinitionId.qualified("test", "RecursiveOwner")
        val node =
            TypeDefinition.partial(
                id = nodeId,
                representation = RepresentationTemplate.createRecord(fields = emptyList(), form = RecordForm.OPEN),
            )
        val branch =
            TypeDefinition.partial(
                id = branchId,
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = branchId, name = "child"),
                                    type = nodeId.template(),
                                ),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
                parents = listOf(nodeId.namedTemplate()),
            )
        val owner =
            TypeDefinition.partial(
                id = ownerId,
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(owner = FieldOwner(definition = ownerId, name = "node"), type = nodeId.template()),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
            )
        val catalog = DefaultCheckedCatalog(generation, listOf(node, branch, owner))

        val prepared =
            DefaultInitializationRuntime(catalog, FactoryNativeBindingRegistry(catalog, emptyList())).prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(ownerId.namedUse()),
                    emptyMap(),
                ),
            )

        prepared.record.fieldMap.getValue("node") shouldBe DataValue.UNFILLED
        prepared.findings shouldBe emptyList()
    }

    test("finite nested applications and recursive collections keep ordinary defaults") {
        val generation = CatalogGeneration(value = "finite recursive initialization")
        val boxId = TypeDefinitionId.qualified("test", "DefaultBox")
        val boxParameter = ParameterKey(owner = boxId, index = 0)
        val box =
            TypeDefinition.partial(
                id = boxId,
                parameters = listOf(TypeParameter.partial(key = boxParameter, name = "T")),
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = boxId, name = "value"),
                                    type = boxParameter.template,
                                ),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
            )
        val treeId = TypeDefinitionId.qualified("test", "DefaultTree")
        val treeParameter = ParameterKey(owner = treeId, index = 0)
        val tree =
            TypeDefinition.partial(
                id = treeId,
                parameters = listOf(TypeParameter.partial(key = treeParameter, name = "T")),
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = treeId, name = "value"),
                                    type = treeParameter.template,
                                ),
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = treeId, name = "children"),
                                    type = StandardTypes.list.template(listOf(treeId.template(listOf(treeParameter.template)))),
                                ),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
            )
        val catalog = DefaultCheckedCatalog(generation, StandardTypes.definitions + listOf(box, tree))
        val runtime = DefaultInitializationRuntime(catalog, FactoryNativeBindingRegistry(catalog, emptyList()))
        val text = ScalarKind.TEXT.use
        val innerBox = boxId.namedUse(listOf(text))

        val boxed =
            runtime.prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(boxId.namedUse(listOf(innerBox.use))),
                    emptyMap(),
                ),
            )
        boxed.findings shouldBe emptyList()
        boxed.record.fieldMap.getValue("value") shouldBe
            DataValue.named(innerBox, DataValue.record(mapOf("value" to DataValue.StringValueWrapper(""))))

        val treeUse = treeId.namedUse(listOf(text))
        val preparedTree =
            runtime.prepareNow(
                recordRequest(
                    generation,
                    TypeSelection.of(treeUse),
                    emptyMap(),
                ),
            )
        preparedTree.findings shouldBe emptyList()
        preparedTree.record.fieldMap shouldBe
            mapOf(
                "value" to DataValue.StringValueWrapper(""),
                "children" to
                    DataValue.named(
                        StandardTypes.list.namedUse(listOf(treeUse.use)),
                        DataValue.listValue(emptyList()),
                    ),
            )
    }
}

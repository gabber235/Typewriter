package com.typewritermc.formula

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.DefaultInitializationRuntime
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.fieldMap
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.conformance.GENERATION
import com.typewritermc.conformance.recordRequest
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.discovery.GeneratedTypeProvider
import com.typewritermc.testkit.generatedProviders
import com.typewritermc.testkit.ready
import com.typewritermc.types.FactoryNativeBindingRegistry
import com.typewritermc.types.MAX_TYPE_DEPTH
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.DefaultCheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.functionTemplate
import com.typewritermc.types.integer
import com.typewritermc.types.integerScalar
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.qualified
import com.typewritermc.types.record
import com.typewritermc.types.template
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.catalog.InputAnswer
import skirout.editor.v1.catalog.PreparationOperation
import skirout.editor.v1.catalog.PreparationTarget
import skirout.editor.v1.catalog.PrepareValueResult
import skirout.editor.v1.catalog.PreparedContent
import skirout.editor.v1.catalog.ValuePreparationRequest
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValuePath

val FunctionTypeTest by testSuite {
    val levelToInt = function("level" to int, result = int)

    test("a function type's stored form is a Formula record") {
        formulaCatalog
            .ready(levelToInt)
            .schema.fields
            .map { it.key } shouldBe listOf("source", "references")
    }

    test("a Formula value is admitted where a function type is expected") {
        formulaCatalog.ready(levelToInt).complete(formulaValue("level * 2")).shouldBeInstanceOf<CompletenessResult.Complete>()
    }

    test("a plain number is refused where a function type is expected") {
        val result = formulaCatalog.ready(levelToInt).complete(DataValue.integer(5))
        result.shouldBeInstanceOf<CompletenessResult.Invalid>().problems.map { it.code } shouldContain "expected_named"
    }

    test("function types with different parameter names are different types") {
        formulaCatalog.isReadableAs(levelToInt, function("rank" to int, result = int)) shouldBe false
        formulaCatalog.isReadableAs(levelToInt, function("level" to int, result = int)) shouldBe true
    }

    test("a function type resolves inside a generic argument") {
        formulaCatalog.resolve(listUse(levelToInt)).shouldBeInstanceOf<Resolution.Ready<*>>()
    }

    test("a function type deeper than the depth limit is refused") {
        val resolution = formulaCatalog.resolve(nestedFunctions(depth = MAX_TYPE_DEPTH + 1))
        resolution.shouldBeInstanceOf<Resolution.Invalid>().diagnostics.map { it.code } shouldContain "type_depth_limit"
    }

    test("preparation takes as the answer for a function input exactly the formula fit admits there") {
        val runtime = DefaultInitializationRuntime(formulaCatalog, formulaBindings)
        val request =
            ValuePreparationRequest(
                catalog = formulaCatalog.generation,
                target = PreparationTarget.ValueWrapper(levelToInt),
                suppliedValue = null,
            )
        val asked = runtime.stepNow(PreparationOperation.StartWrapper(request)).shouldBeInstanceOf<PrepareValueResult.NeedsInputWrapper>()
        val named = formulaValue("level * 2")
        val bare = (named as DataValue.NamedWrapper).value.payload
        val answered =
            listOf(named, bare).map { answer ->
                runtime.stepNow(
                    PreparationOperation.createResume(
                        draft = asked.value,
                        answers = listOf(InputAnswer(path = ValuePath.root, value = answer)),
                    ),
                )
            }

        formulaCatalog.ready(levelToInt).complete(bare).shouldBeInstanceOf<CompletenessResult.Invalid>()
        answered.first().shouldBeInstanceOf<PrepareValueResult.ReadyWrapper>()
        answered
            .last()
            .shouldBeInstanceOf<PrepareValueResult.UnavailableErrorWrapper>()
            .value.findings
            .map { it.message } shouldBe listOf("The answer does not match its applied type.")
    }

    test("a Var starts as the plain default of what it holds") {
        val runtime = DefaultInitializationRuntime(formulaCatalog, formulaBindings)

        val prepared =
            runtime.prepareNow(
                ValuePreparationRequest(
                    catalog = formulaCatalog.generation,
                    target = PreparationTarget.ValueWrapper(varOf(int)),
                    suppliedValue = null,
                ),
            )

        prepared.findings shouldBe emptyList()
        prepared.content shouldBe
            PreparedContent.ValueWrapper(DataValue.named(varValue(int), DataValue.record(mapOf("value" to DataValue.integer(0)))))
    }

    test("a named formula supplied alongside an initializer is retained") {
        val holder = TypeDefinitionId.qualified("test.formula", "Holder")
        val rule = FieldOwner(definition = holder, name = "rule")
        val label = FieldOwner(definition = holder, name = "label")
        val int32 = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).template
        val catalog =
            DefaultCheckedCatalog(
                GENERATION,
                StandardTypes.definitions +
                    generatedProviders<GeneratedTypeProvider>(GeneratedProviderKind.Type).map(GeneratedTypeProvider::definition).distinctBy(
                        TypeDefinition::id,
                    ) +
                    TypeDefinition.partial(
                        id = holder,
                        representation =
                            RepresentationTemplate.createRecord(
                                fields =
                                    listOf(
                                        FieldDeclaration.partial(
                                            owner = rule,
                                            type = functionTemplate(parameters = listOf("level" to int32), result = int32),
                                        ),
                                        FieldDeclaration.partial(
                                            owner = label,
                                            type = ScalarKind.TEXT.template,
                                        ),
                                    ),
                                form = RecordForm.CONCRETE,
                            ),
                    ),
            )
        val runtime =
            DefaultInitializationRuntime(catalog, FactoryNativeBindingRegistry(catalog, emptyList(), mapOf(label to { "formula" })))
        val formula = formulaValue("level * 2")

        val prepared =
            runtime.stepNow(
                PreparationOperation.StartWrapper(
                    recordRequest(GENERATION, TypeSelection.of(holder.namedUse(emptyList())), mapOf("rule" to formula)),
                ),
            )

        prepared.shouldBeInstanceOf<PrepareValueResult.ReadyWrapper>().value.findings shouldBe emptyList()
        val record = (prepared.value.content as PreparedContent.RecordWrapper).value
        record.fieldMap shouldBe mapOf("rule" to formula, "label" to DataValue.StringValueWrapper("formula"))
    }
}

package com.typewritermc.formula

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.DefaultInitializationRuntime
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.root
import com.typewritermc.testkit.ready
import com.typewritermc.types.MAX_TYPE_DEPTH
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.integer
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.catalog.InputAnswer
import skirout.editor.v1.catalog.PreparationOperation
import skirout.editor.v1.catalog.PreparationTarget
import skirout.editor.v1.catalog.PrepareValueResult
import skirout.editor.v1.catalog.ValuePreparationRequest
import skirout.editor.v1.type_catalog.DataValue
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
}

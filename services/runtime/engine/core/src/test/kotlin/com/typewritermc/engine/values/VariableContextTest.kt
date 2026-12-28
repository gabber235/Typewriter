package com.typewritermc.engine.values

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.VariableDefinition
import com.typewritermc.engine.pages.VariableFields
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.book
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.Evaluate
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.Type
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ScalarKind

@OptIn(GeneratedSdkApi::class)
val VariableContextTest by testSuite {
    test("a global stored variable is not evaluated from the authoring view") {
        val selected =
            PublishedResource(
                "selected",
                VariableDefinition.id.use(listOf(ScalarKind.UNIT.use, ScalarKind.BOOLEAN.use)),
                Variable<Unit, Boolean>(Ref(ResourceId("page")), GraphPlacement(), "selected", default = Var.Value(false)),
                export = VariableFields.default.path,
            )
        val values = FormulaPublication(selected, book("audience", Var.Computed(formula("selected", "selected")))).content().values
        val graph = TrackedGraph<ValueSource>(values.execution)
        GraphWork.counted(record = {}) { work ->
            val reads = graph.pin(work)
            val audience = reads.read(FormulasOf(ResourceId("audience").toSkir())).single()
            checkNotNull(reads.read(CheckFormula(audience.at))).problems shouldBe emptyList()
            reads.read(Evaluate(audience.holder)) shouldBe Evaluation.NotEvaluated
        }
        val runtime = values.execution.withStoredRows(now = null) { null }
        runtime.read(
            skirout.editor.v1.type_catalog.ValueLocation(
                resource = ResourceId("audience").toSkir(),
                path = com.typewritermc.library.BookFields.condition.path,
            ),
        ) shouldBe false
    }

    test("a player variable requires its key when checked and stays dynamic during authoring") {
        val selected =
            PublishedResource(
                "selected",
                VariableDefinition.id.use(listOf(ProtagonistDefinition.id.use(), ScalarKind.BOOLEAN.use)),
                Variable<Protagonist, Boolean>(
                    Ref(ResourceId("page")),
                    GraphPlacement(),
                    "selected",
                    keys = listOf(Parameter("protagonist", Type(ProtagonistDefinition.id.use()))),
                    default = Var.Value(false),
                ),
                export = VariableFields.default.path,
            )
        val values =
            FormulaPublication(
                selected,
                book("audience", Var.Computed(formula("selected", "selected"))),
                definition(
                    "invalid",
                    ScalarKind.BOOLEAN.use,
                    Var.Computed<Boolean, com.typewritermc.formula.DefinitionScope>(formula("selected", "selected")),
                ),
            ).content().values
        val graph = TrackedGraph<ValueSource>(values.execution)
        GraphWork.counted(record = {}) { work ->
            val reads = graph.pin(work)
            val audience = reads.read(FormulasOf(ResourceId("audience").toSkir())).single()
            val checked = checkNotNull(reads.read(CheckFormula(audience.at)))
            checked.problems shouldBe emptyList()
            checked.reads.context shouldBe setOf("protagonist")
            reads.read(Evaluate(audience.holder)) shouldBe Evaluation.NotEvaluated
            val invalid = reads.read(FormulasOf(ResourceId("invalid").toSkir())).single()
            checkNotNull(reads.read(CheckFormula(invalid.at))).problems.map { it.code } shouldContain "formula_context_unfillable"
        }
    }
}

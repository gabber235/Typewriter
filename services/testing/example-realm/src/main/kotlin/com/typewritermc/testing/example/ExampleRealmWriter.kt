package com.typewritermc.testing.example

import build.skir.Serializer
import build.skir.Serializers
import com.typewritermc.realm.testing.PanelAnswer
import com.typewritermc.realm.testing.PanelAnswers
import kotlinx.coroutines.runBlocking
import skirout.editor.v1.authoring.AuthoringState
import skirout.editor.v1.catalog.EditorCatalog
import skirout.editor.v1.catalog.PreparationDraft
import skirout.editor.v1.formula.CompleteFormulaRequest
import skirout.editor.v1.formula.CompleteFormulaResponse
import skirout.editor.v1.formula.DisplayFormulaRequest
import skirout.editor.v1.formula.DisplayFormulaResponse
import skirout.editor.v1.formula.ExplainFormulaRequest
import skirout.editor.v1.formula.ExplainFormulaResponse
import skirout.editor.v1.publication.PublicationView
import skirout.editor.v1.resource_operations.ResolveDropCandidatesRequest
import skirout.editor.v1.resource_operations.ResolveDropCandidatesResult
import skirout.editor.v1.resource_operations.ResolveResourceOperationsRequest
import skirout.editor.v1.resource_operations.ResolveResourceOperationsResult
import java.nio.file.Path
import kotlin.io.path.createDirectories
import kotlin.io.path.writeBytes
import kotlin.io.path.writeText

/**
 * Writes the example realm into the directory of the first argument, from the packed artifacts the others name:
 * `catalog.bin` and `state.bin` as the panel receives them, `starts.bin`, how each type starts, and `answers.json`, what
 * the Realm answered to a panel at work in the content. The answers are lists by the name of their method, each holding
 * pairs of an answer and the questions it was given to. The same catalog types
 * the contents of `large-state.bin` and `troubled-state.bin`; `troubled-review.bin` is why the last cannot be published.
 */
fun main(args: Array<String>) {
    val directory = Path.of(args.first()).createDirectories()
    val artifacts = args.drop(1).map(Path::of)
    val realm = runBlocking { exampleRealm(artifacts) }
    val large = runBlocking { exampleState(artifacts, largeContent) }
    directory.resolve("catalog.bin").writeBytes(EditorCatalog.serializer.toBytes(realm.catalog).toByteArray())
    directory.resolve("state.bin").writeBytes(AuthoringState.serializer.toBytes(realm.state).toByteArray())
    val troubled = runBlocking { troubledRealm(artifacts) }
    directory.resolve("troubled-state.bin").writeBytes(AuthoringState.serializer.toBytes(troubled.state).toByteArray())
    directory.resolve("troubled-review.bin").writeBytes(PublicationView.serializer.toBytes(troubled.review).toByteArray())
    directory.resolve("large-state.bin").writeBytes(AuthoringState.serializer.toBytes(large).toByteArray())
    directory.resolve("starts.bin").writeBytes(Serializers.list(PreparationDraft.serializer).toBytes(realm.starts).toByteArray())
    directory.resolve("answers.json").writeText(realm.answers.toJson())
}

private fun PanelAnswers.toJson(): String =
    listOf(
        "CompleteFormula" to completions.toJson(CompleteFormulaRequest.serializer, CompleteFormulaResponse.serializer),
        "DisplayFormula" to displays.toJson(DisplayFormulaRequest.serializer, DisplayFormulaResponse.serializer),
        "ExplainFormula" to explanations.toJson(ExplainFormulaRequest.serializer, ExplainFormulaResponse.serializer),
        "ResolveResourceOperations" to
            operations.toJson(ResolveResourceOperationsRequest.serializer, ResolveResourceOperationsResult.serializer),
        "ResolveDropCandidates" to drops.toJson(ResolveDropCandidatesRequest.serializer, ResolveDropCandidatesResult.serializer),
    ).joinToString(",", "{", "}") { (method, answers) -> "\"$method\":$answers" }

private fun <Q, A> List<PanelAnswer<Q, A>>.toJson(
    questions: Serializer<Q>,
    answers: Serializer<A>,
): String = joinToString(",", "[", "]") { "[${answers.toJsonCode(it.answer)},${Serializers.list(questions).toJsonCode(it.questions)}]" }

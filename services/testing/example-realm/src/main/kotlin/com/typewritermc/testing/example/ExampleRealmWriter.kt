package com.typewritermc.testing.example

import build.skir.Serializer
import build.skir.Serializers
import com.typewritermc.realm.testing.PanelAnswer
import com.typewritermc.realm.testing.PanelAnswers
import kotlinx.coroutines.runBlocking
import skirout.editor.v1.authoring.AuthoringState
import skirout.editor.v1.catalog.EditorCatalog
import skirout.editor.v1.catalog.PreparationDraft
import skirout.editor.v1.content_types.ResolveContentTypesRequest
import skirout.editor.v1.content_types.ResolveContentTypesResponse
import skirout.editor.v1.formula.CompleteFormulaRequest
import skirout.editor.v1.formula.CompleteFormulaResponse
import skirout.editor.v1.formula.DisplayFormulaRequest
import skirout.editor.v1.formula.DisplayFormulaResponse
import skirout.editor.v1.formula.ExplainFormulaRequest
import skirout.editor.v1.formula.ExplainFormulaResponse
import skirout.editor.v1.publication.PublicationView
import skirout.editor.v1.resource_operations.InspectResourceRequest
import skirout.editor.v1.resource_operations.InspectResourceResult
import skirout.editor.v1.resource_operations.ResolveDropCandidatesRequest
import skirout.editor.v1.resource_operations.ResolveDropCandidatesResult
import skirout.editor.v1.resource_operations.ResolveResourceOperationsRequest
import skirout.editor.v1.resource_operations.ResolveResourceOperationsResult
import java.io.File
import java.nio.file.Path
import kotlin.io.path.createDirectories
import kotlin.io.path.writeBytes
import kotlin.io.path.writeText

/**
 * Writes the example realm into the directory of the first argument, from the packed artifacts the second names, as a
 * path of the platform. `catalog.bin` and `state.bin` are as the panel receives them, `starts.bin` is how each type
 * starts, and `answers.json` what the Realm answered to a panel at work in the content: lists by the name of their
 * method, each holding pairs of an answer and the questions it was given to. `sources.json` says which module declares
 * each part of the catalog, see [CatalogSources].
 *
 * The same catalog types the contents of `large-state.bin`, `values-state.bin` and `troubled-state.bin`;
 * `troubled-review.bin` is why the last cannot be published. The files that start with `conformance` are the same of a
 * Realm that also has the artifacts of the third argument.
 */
fun main(args: Array<String>) {
    val directory = Path.of(args[0]).createDirectories()
    val (artifacts, conformance) = args.drop(1).map { paths -> paths.split(File.pathSeparator).map(Path::of) }
    val shipped = exampleCatalog(artifacts)
    val conforming = exampleCatalog(artifacts + conformance)
    runBlocking {
        val realm = exampleRealm(shipped)
        directory.write("", realm)
        directory.writeSources("", catalogSources(artifacts, shipped, realm.saved.catalog))
        val conformanceRealm = exampleRealm(conforming, conformanceContent)
        directory.write("conformance-", conformanceRealm)
        directory.writeSources("conformance-", catalogSources(artifacts + conformance, conforming, conformanceRealm.saved.catalog))
        directory.write("large-state.bin", savedContent(shipped, largeContent).state)
        directory.write("values-state.bin", everyValue(shipped).state)
        val troubled = troubledRealm(shipped)
        directory.write("troubled-state.bin", troubled.state)
        directory.resolve("troubled-review.bin").writeBytes(PublicationView.serializer.toBytes(troubled.review).toByteArray())
    }
}

private fun Path.write(
    prefix: String,
    realm: ExampleRealm,
) {
    resolve("${prefix}catalog.bin").writeBytes(EditorCatalog.serializer.toBytes(realm.saved.catalog).toByteArray())
    write("${prefix}state.bin", realm.saved.state)
    resolve("${prefix}starts.bin").writeBytes(Serializers.list(PreparationDraft.serializer).toBytes(realm.starts).toByteArray())
    resolve("${prefix}answers.json").writeText(realm.answers.toJson())
}

private fun Path.writeSources(
    prefix: String,
    sources: CatalogSources,
) = resolve("${prefix}sources.json").writeText(sources.toJson())

private fun Path.write(
    name: String,
    state: AuthoringState,
) = resolve(name).writeBytes(AuthoringState.serializer.toBytes(state).toByteArray())

private fun PanelAnswers.toJson(): String =
    listOf(
        "CompleteFormula" to completions.toJson(CompleteFormulaRequest.serializer, CompleteFormulaResponse.serializer),
        "DisplayFormula" to displays.toJson(DisplayFormulaRequest.serializer, DisplayFormulaResponse.serializer),
        "ExplainFormula" to explanations.toJson(ExplainFormulaRequest.serializer, ExplainFormulaResponse.serializer),
        "ResolveResourceOperations" to
            operations.toJson(ResolveResourceOperationsRequest.serializer, ResolveResourceOperationsResult.serializer),
        "ResolveDropCandidates" to drops.toJson(ResolveDropCandidatesRequest.serializer, ResolveDropCandidatesResult.serializer),
        "ResolveContentTypes" to contentTypes.toJson(ResolveContentTypesRequest.serializer, ResolveContentTypesResponse.serializer),
        "InspectResource" to inspections.toJson(InspectResourceRequest.serializer, InspectResourceResult.serializer),
    ).joinToString(",", "{", "}") { (method, answers) -> "\"$method\":$answers" }

private fun <Q, A> List<PanelAnswer<Q, A>>.toJson(
    questions: Serializer<Q>,
    answers: Serializer<A>,
): String = joinToString(",", "[", "]") { "[${answers.toJsonCode(it.answer)},${Serializers.list(questions).toJsonCode(it.questions)}]" }

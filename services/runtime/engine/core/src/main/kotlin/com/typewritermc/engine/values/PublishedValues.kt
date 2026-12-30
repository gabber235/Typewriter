package com.typewritermc.engine.values

import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.discovery.OwnedConfigurationUse
import com.typewritermc.engine.runtime.AdmittedPublication
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.books.CopiedLink
import com.typewritermc.formula.chain.PublishedOutputs
import com.typewritermc.formula.eval.NoAnswerYet
import com.typewritermc.formula.execution.PublishedCatalog
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeDefinition

/**
 * The values of one applied publication, as the engine graph reads them: each resource's stored [records], what a
 * formula naming it reads ([exports], as the realm compiled them), the [catalog] that reads them, with the
 * [contentTypes] the publication declares, its [bindings], what formulas call and name ([formulas]), and the [outputs]
 * chains carry through it, without which no formula reads one.
 */
class PublishedValues(
    publication: AdmittedPublication,
    val formulas: EngineFormulas,
    uses: List<OwnedConfigurationUse>,
    val outputs: PublishedOutputs,
) {
    private val graph = publication.graph
    private val content = graph.values
    val bindings: NativeBindingRegistry = publication.bindings
    val contentTypes: List<TypeDefinition> = publication.contentTypes
    val catalog: CheckedCatalog = PublishedCatalog(publication.catalog)
    val records = content.records
    val exports = content.exports
    val owners = content.rootOwners
    val copies = content.copies

    /** The links of [relation] in every copy that runs. */
    fun linksOf(relation: RelationId): List<CopiedLink> = graph.linksOf(relation)

    val execution by lazy {
        com.typewritermc.formula.execution.ExecutionValues(
            records,
            exports,
            catalog,
            bindings,
            formulas.functions,
            formulas.typeNames,
            formulas.typeExtensions,
            owners = owners,
            outputs = outputs,
            literals = formulas.literals,
            copies = copies,
        )
    }
    val configurations = records.entries.singleOrNull { it.value.configuration.definition == ConfigurationsDefinition.id }?.key
    val slots = uses.associate { it.use to it.origin.owner }
}

/** A value of an entry could not be read: it is not published, its formula has problems, or its evaluation failed. */
class FormulaReadException(
    message: String,
    cause: Throwable? = null,
    /** What the evaluation failed with, when it ran. */
    val reason: FormulaFailure? = null,
) : IllegalStateException(message, cause)

/**
 * A read that has no answer yet: the input it reads is demanded but not loaded. It is never folded into null, absent or
 * false. The query that met it fails as a recorded read, and reruns once the input arrives in an advance of the graph.
 */
class NotLoaded(
    what: String,
) : NoAnswerYet("$what is not loaded yet.")

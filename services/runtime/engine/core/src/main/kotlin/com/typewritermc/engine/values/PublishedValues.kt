package com.typewritermc.engine.values

import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The values of one applied publication, as the engine graph reads them: each resource's stored [records], the path
 * inside each resource a formula naming it reads ([exports], as the realm compiled them), the [catalog] with the
 * [contentTypes] the publication declares, its [bindings], and what formulas call and name ([formulas]).
 */
class PublishedValues(
    val records: Map<ResourceId, AuthoringRecord>,
    val exports: Map<ResourceId, ValuePath>,
    val catalog: CheckedCatalog,
    val bindings: NativeBindingRegistry,
    val formulas: EngineFormulas,
    val contentTypes: List<TypeDefinition>,
    val variables: Set<ResourceId> = emptySet(),
) {
    val execution by lazy {
        com.typewritermc.formula.execution.ExecutionValues(
            records,
            exports,
            catalog,
            bindings,
            formulas.functions,
            formulas.typeNames,
            formulas.typeExtensions,
            variables,
        )
    }
}

/** A value of an entry could not be read: it is not published, its formula has problems, or its evaluation failed. */
class FormulaReadException(
    message: String,
    cause: Throwable? = null,
) : IllegalStateException(message, cause)

/**
 * A read that has no answer yet: the input it reads is demanded but not loaded. It is never folded into null, absent or
 * false. The query that met it fails as a recorded read, and reruns once the input arrives in an advance of the graph.
 */
class NotLoaded(
    what: String,
) : IllegalStateException("$what is not loaded yet.")

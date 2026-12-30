@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.discovery

import com.typewritermc.authoring.CheckedResourceDisplay
import com.typewritermc.authoring.DefaultDisplay_ResourceDisplayProvider
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.ResourceDisplaySubject
import com.typewritermc.expression.descendants
import com.typewritermc.expression.operations.PortableOperationCatalog
import com.typewritermc.presentation.LexicalBinding
import com.typewritermc.presentation.PresentationTyping
import com.typewritermc.types.ColorDefinition
import com.typewritermc.types.IconDefinition
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.isReady
import com.typewritermc.types.catalog.of
import com.typewritermc.types.definition
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.qualified
import com.typewritermc.types.template
import com.typewritermc.types.toTemplate
import com.typewritermc.types.unknownVariant
import com.typewritermc.types.use
import kotlinx.coroutines.CancellationException
import skirout.editor.v1.diagnostic.DeclarationDiagnostic
import skirout.editor.v1.diagnostic.DeclarationOrigin
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate

/** The displays a catalog publishes and the diagnostics of the ones it rejected. */
internal class ResourceDisplayCollection(
    val displays: List<CheckedResourceDisplay>,
    val diagnostics: List<DeclarationDiagnostic>,
    val callbackFailures: List<CatalogCallbackFailure>,
)

/**
 * Builds, checks and publishes the declared resource displays.
 *
 * Each formula may read only the subject through [ResourceDisplaySubject.binding]: another input, such as a host
 * context value, or a read of another resource is rejected (`display_reads_context`), so editors can name a
 * resource from its own record. Formulas are checked against every subject the target covers: the target
 * type, or every resource type for the any resource display (`invalid_resource_display`). Two displays for one
 * target are ambiguous, so neither is published (`duplicate_resource_display`), except that an extension's any
 * resource display never displaces the framework [com.typewritermc.authoring.DefaultDisplay]: only the extension's is
 * rejected. Rejections are published as diagnostics without quarantining the target, whose resources fall back to a
 * less specific display.
 */
internal fun collectResourceDisplays(
    displays: List<OwnedResourceDisplay>,
    definitions: Map<TypeDefinitionId, TypeDefinition>,
    resourceTypes: List<TypeDefinitionId>,
    checked: CheckedCatalog,
    typing: PresentationTyping,
): ResourceDisplayCollection {
    val diagnostics = mutableListOf<DeclarationDiagnostic>()
    val callbackFailures = mutableListOf<CatalogCallbackFailure>()
    val compiled =
        displays.mapNotNull { owned ->
            val target = owned.provider.target
            val affected = target.affected
            val origins = listOf(DeclarationOrigin(owner = owned.origin.owner))
            // A display names resources by definition only; arguments never pick a display.
            if (target is ResourceMatch.TypeWrapper) {
                diagnostics += DeclarationDiagnostic.of(affected, "invalid_resource_display", origins)
                return@mapNotNull null
            }
            if (target is ResourceMatch.DefinitionWrapper && !checked.isReady(target.value)) return@mapNotNull null
            val formulas =
                try {
                    owned.provider.formulas().let { Triple(it.label.toNode(), it.accent.toNode(), it.icon.toNode()) }
                } catch (cancellation: CancellationException) {
                    throw cancellation
                } catch (cause: Exception) {
                    callbackFailures += CatalogCallbackFailure(owned.origin, CatalogCallback.Display(target), cause)
                    diagnostics += DeclarationDiagnostic.of(affected, "resource_display_build_failed", origins)
                    return@mapNotNull null
                }
            val (label, accent, icon) = formulas
            if (listOf(label, accent, icon).any { it.readsContext() }) {
                diagnostics += DeclarationDiagnostic.of(affected, "display_reads_context", origins)
                return@mapNotNull null
            }
            val subjects =
                when (target) {
                    is ResourceMatch.DefinitionWrapper -> listOf(target.value)
                    ResourceMatch.ANY_RESOURCE -> resourceTypes
                    else -> unknownVariant(target)
                }.mapNotNull { definitions[it] }
                    .filter { checked.isReady(it.id) }
            val programs =
                listOf(label to TEXT, accent to ColorDefinition.use.use, icon to IconDefinition.use.use).map { (node, expected) ->
                    typing.checkAgainst(node, expected.toTemplate(), subjects)
                }
            if (programs.any { it == null }) {
                diagnostics += DeclarationDiagnostic.of(affected, "invalid_resource_display", origins)
                return@mapNotNull null
            }
            owned to CheckedResourceDisplay(target, programs[0]!!, programs[1]!!, programs[2]!!)
        }
    val published =
        compiled.groupBy { (_, display) -> display.target }.flatMap { (target, declared) ->
            // The framework default stays the fallback of every resource, so only competing any resource displays go.
            val kept = declared.singleOrNull() ?: declared.singleOrNull { (owned, _) -> owned.isFrameworkDefault }
            val rejected = declared.filterNot { it === kept }
            if (rejected.isNotEmpty()) {
                diagnostics +=
                    DeclarationDiagnostic.of(
                        target.affected,
                        "duplicate_resource_display",
                        rejected.map { (owned, _) -> DeclarationOrigin(owner = owned.origin.owner) },
                    )
            }
            listOfNotNull(kept?.second)
        }
    return ResourceDisplayCollection(published, diagnostics, callbackFailures)
}

/**
 * [node] when it checks for one result type against every one of [subjects], or null when it fails for one. A
 * generic subject binds its free type parameters to opaque stand ins, as generic presentation material does, so the
 * formula is accepted only when it holds for every argument.
 */
private fun PresentationTyping.checkAgainst(
    node: ExpressionNode,
    expected: TypeTemplate,
    subjects: List<TypeDefinition>,
): ExpressionNode? {
    val failed =
        subjects.any { subject ->
            val template =
                TypeTemplate.NamedWrapper(
                    subject.id.namedTemplate(subject.parameters.map { TypeTemplate.ParameterWrapper(it.key) }),
                )
            val binding = mapOf(ResourceDisplaySubject.binding to LexicalBinding(template, mayBeMissing = true))
            check(node, binding, expected, mayBeMissing = true).isNotEmpty()
        }
    return node.takeUnless { failed }
}

/**
 * Whether this formula reads anything but its subject: an input other than the subject, such as a host context
 * value, or another resource. Reading the subject's type from the catalog stays allowed.
 */
private fun ExpressionNode.readsContext(): Boolean =
    descendants().any { node ->
        (node is ExpressionNode.InputWrapper && node.value.binding.value != ResourceDisplaySubject.binding.value) ||
            (node is ExpressionNode.CallWrapper && node.value.operation in RESOURCE_READS)
    }

private val RESOURCE_READS =
    listOf(
        PortableOperationCatalog.RESOURCE_VALUE,
        PortableOperationCatalog.RESOURCE_VALUE_OF,
        PortableOperationCatalog.RESOURCE_IDENTITY,
        PortableOperationCatalog.RESOURCE_CONFIGURATION,
    ).map { it.id }.toSet()

/** The type a diagnostic of a declaration is reported on; any resource declarations report on the unpublished Resource. */
internal val ResourceMatch.affected: TypeDefinitionId
    get() = definition ?: ANY_RESOURCE

/** `Resource`, which every resource type names as its parent, though it is no published type itself. */
internal val ANY_RESOURCE = TypeDefinitionId.qualified("kotlin", "com.typewritermc.types.Resource")

private val TEXT = ScalarKind.TEXT.use

/**
 * Whether this is the framework's [com.typewritermc.authoring.DefaultDisplay]. Providers load in their artifact's own
 * class loader, so the generated provider is recognized by class name rather than class identity.
 */
private val OwnedResourceDisplay.isFrameworkDefault: Boolean
    get() = provider::class.java.name == DefaultDisplay_ResourceDisplayProvider::class.java.name

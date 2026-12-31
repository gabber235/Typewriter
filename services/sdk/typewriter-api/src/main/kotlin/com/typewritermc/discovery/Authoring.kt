@file:OptIn(com.typewritermc.authoring.GeneratedSdkApi::class)

package com.typewritermc.discovery

import com.typewritermc.configuration.CollectedConfiguration
import com.typewritermc.configuration.ConfigurationCollectionScope
import com.typewritermc.presentation.PresentationBuildBinding
import com.typewritermc.presentation.PresentationBuildScope
import com.typewritermc.presentation.PresentationReference
import com.typewritermc.presentation.PresentationRuntime
import com.typewritermc.presentation.holdsOnlyParts
import com.typewritermc.presentation.of
import skirout.editor.v1.catalog.PresentationDescriptor
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.catalog.PresentationTarget
import skirout.editor.v1.type_catalog.NamedTypeTemplate
import skirout.editor.v1.type_catalog.PresentationId
import skirout.editor.v1.type_catalog.TypeTemplate

/** A group of named rules, presentations and configuration uses. Each property must be a stored contribution. */
interface Authoring

class RuleBlock internal constructor(
    private val type: GeneratedTypeProvider,
    private val body: (ConfigurationCollectionScope) -> Unit,
) : GeneratedRulesProvider {
    override val target get() = type.definition.id

    override fun collect(scope: ConfigurationCollectionScope): CollectedConfiguration {
        body(scope)
        return scope.collected()
    }
}

class ViewBlock internal constructor(
    private val type: GeneratedTypeProvider,
    private val roles: Set<PresentationRole>,
    private val priority: Int,
    private val shared: PresentationReference?,
    private val pieces: Boolean,
    private val body: (PresentationBuildScope) -> Unit,
) : PresentationReference {
    fun bind(
        runtime: PresentationRuntime,
        name: String,
    ) = object : GeneratedPresentationProvider {
        override val references = listOfNotNull(this@ViewBlock, shared)

        override fun descriptor(origin: ProviderOrigin) =
            PresentationDescriptor
                .of(
                    PresentationId(namespace = origin.artifact.value, name = name),
                    origin.owner,
                    PresentationTarget.NamedWrapper(
                        NamedTypeTemplate(
                            definition = type.definition.id,
                            arguments =
                                type.definition.parameters.map {
                                    TypeTemplate.ParameterWrapper(it.key)
                                },
                        ),
                    ),
                    roles,
                    priority,
                    pieces,
                ).also { descriptor -> references.forEach { runtime.register(it, descriptor) } }

        override fun build(binding: PresentationBuildBinding) =
            runtime.build(binding, body).also { result ->
                require(!pieces || result.layout.holdsOnlyParts()) {
                    "This only says what parts are, so a layout of its own would never show. Put it inside a part."
                }
            }
    }
}

abstract class AuthoringType<R, P>(
    private val ruleScope: (ConfigurationCollectionScope) -> R,
    private val viewScope: (PresentationBuildScope) -> P,
) : GeneratedTypeProvider {
    fun rules(block: R.() -> Unit) = RuleBlock(this) { ruleScope(it).block() }

    fun presentation(
        roles: Set<PresentationRole> = setOf(PresentationRole.INSPECTOR),
        priority: Int = 0,
        shared: PresentationReference? = null,
        block: P.() -> Unit,
    ) = ViewBlock(this, roles.toSet(), priority, shared, pieces = false) { viewScope(it).block() }

    /**
     * Gives only parts, for this type and every type below it, which layouts of [role] ask for. All it says nothing about
     * still comes from the nearest type that does. Public functions such as `canvasCard` name what a role is for.
     */
    internal fun parts(
        role: PresentationRole,
        block: P.(PresentationBuildScope) -> Unit,
    ) = ViewBlock(this, setOf(role), priority = 0, shared = null, pieces = true) { viewScope(it).block(it) }
}

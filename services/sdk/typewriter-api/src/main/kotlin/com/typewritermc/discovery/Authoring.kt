@file:OptIn(com.typewritermc.authoring.GeneratedSdkApi::class)

package com.typewritermc.discovery

import com.typewritermc.configuration.CollectedConfiguration
import com.typewritermc.configuration.ConfigurationCollectionScope
import com.typewritermc.presentation.PresentationBuildBinding
import com.typewritermc.presentation.PresentationBuildScope
import com.typewritermc.presentation.PresentationReference
import com.typewritermc.presentation.PresentationRuntime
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
                ).also { descriptor -> references.forEach { runtime.register(it, descriptor) } }

        override fun build(binding: PresentationBuildBinding) = runtime.build(binding, body)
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
    ) = ViewBlock(this, roles.toSet(), priority, shared) { viewScope(it).block() }
}

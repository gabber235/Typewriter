@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.engine.delivery.testing

import com.typewritermc.authoring.AppliedNativeArguments
import com.typewritermc.authoring.BoundPath
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.discovery.GeneratedTypeProvider
import com.typewritermc.engine.values.testing.recordDefinition
import com.typewritermc.events.Event
import com.typewritermc.events.EventDefinition
import com.typewritermc.events.EventShape
import com.typewritermc.events.ruleType
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.types.GeneratedNativeField
import com.typewritermc.types.GeneratedRecordNativeBinding
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingFactory
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.declared
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.NamedTypeTemplate
import skirout.editor.v1.type_catalog.NativeBindingId
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse
import kotlin.reflect.KClass

/** Asks for the name of [protagonist] for the field [into]. */
data class NameAsked(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<String>,
) : Event

class NameAskedShape : EventShape<NameAsked> {
    override val event = NameAsked::class
    override val subjectType = Protagonist::class
    override val identityTypes = mapOf("protagonist" to Protagonist::class.ruleType())

    override fun subject(event: NameAsked): Identity = event.protagonist

    override fun identities(event: NameAsked) = mapOf("protagonist" to event.protagonist)
}

private val TEXT: TypeUse = ScalarKind.TEXT.use
private val PATH: TypeUse = StandardTypes.BoundPath.id.use(listOf(TEXT))

/** The catalog declaration of [NameAsked], as codegen declares one. */
object NameAskedDefinition : GeneratedTypeProvider {
    val id: TypeDefinitionId = TypeDefinitionId.declared("e1f0000000000000000000000000c001")

    override val definition: TypeDefinition =
        recordDefinition(
            id,
            "protagonist" to TypeTemplate.createNamed(definition = ProtagonistDefinition.id, arguments = emptyList()),
            "into" to PATH.toTemplate(),
            parents = listOf(NamedTypeTemplate(definition = EventDefinition.id, arguments = emptyList())),
        )
    override val nativeClass: KClass<*> = NameAsked::class
    override val name: String = "NameAsked"
}

/** Binds [NameAsked] as codegen binds an event. */
object NameAskedBindingFactory : NativeBindingFactory {
    override val definition: TypeDefinitionId = NameAskedDefinition.id
    override val provider: NativeBindingId = NativeBindingId(value = "test.name_asked")
    override val nativeClass: KClass<*> = NameAsked::class

    @Suppress("UNCHECKED_CAST")
    override fun bind(
        actual: CheckedType,
        arguments: AppliedNativeArguments,
    ): NativeBinding<*> =
        GeneratedRecordNativeBinding(
            checked = actual,
            provider = provider,
            signature = "test.name_asked",
            nativeClass = NameAsked::class,
            fields =
                listOf(
                    GeneratedNativeField(
                        "protagonist",
                        { arguments.resolver.bind(ProtagonistDefinition.id.use()) },
                        NameAsked::protagonist,
                    ),
                    GeneratedNativeField("into", { arguments.resolver.bind(PATH) }, NameAsked::into),
                ),
            construct = { fields -> NameAsked(fields["protagonist"] as Protagonist, fields["into"] as BoundPath<String>) },
        )
}

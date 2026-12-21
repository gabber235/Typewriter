package com.typewritermc.types.codegen

import com.google.devtools.ksp.getAllSuperTypes
import com.google.devtools.ksp.processing.KSPLogger
import com.google.devtools.ksp.symbol.ClassKind
import com.google.devtools.ksp.symbol.KSAnnotated
import com.google.devtools.ksp.symbol.KSClassDeclaration
import com.google.devtools.ksp.symbol.KSDeclaration
import com.google.devtools.ksp.symbol.KSPropertyDeclaration
import com.google.devtools.ksp.symbol.Modifier
import com.google.devtools.ksp.symbol.Nullability
import com.squareup.kotlinpoet.CodeBlock
import com.squareup.kotlinpoet.FunSpec
import com.squareup.kotlinpoet.TypeSpec
import com.squareup.kotlinpoet.ksp.toClassName
import com.typewritermc.codegen.GeneratedFile
import com.typewritermc.codegen.GeneratedOutput
import com.typewritermc.codegen.TypewriterApi
import com.typewritermc.discovery.GeneratedProviderKind

/** Index each contribution separately so hosts can load just the roles they support. */
internal class AuthoringProcessor(
    private val output: GeneratedOutput,
    private val logger: KSPLogger,
) {
    fun process(
        owner: KSClassDeclaration,
        deferred: MutableList<KSAnnotated>,
    ) {
        if (owner.getAllSuperTypes().none { it.declaration.qualifiedName?.asString() == TypewriterApi.Authoring.canonicalName }) {
            checkUnowned(owner.declarations)
            return
        }
        if (owner.classKind == ClassKind.INTERFACE) return
        if (owner.classKind != ClassKind.OBJECT) {
            logger.error("Declare authoring contributions on an object.", owner)
            return
        }
        owner.declarations.filterIsInstance<KSPropertyDeclaration>().forEach { property ->
            val type = property.type.resolve()
            if (type.isError) {
                deferred += owner
                return@forEach
            }
            val kind = kinds[type.declaration.qualifiedName?.asString()]
            if (type.nullability == Nullability.NULLABLE || kind == null) {
                logger.error("Keep the inferred type of a rules, presentation or configuration declaration.", property)
                return@forEach
            }
            emit(owner, property, kind)
        }
    }

    private val kinds =
        mapOf(
            TypewriterApi.ConfigurationUse.canonicalName to GeneratedProviderKind.ConfigurationUse,
            TypewriterApi.RuleBlock.canonicalName to GeneratedProviderKind.Rules,
            TypewriterApi.ViewBlock.canonicalName to GeneratedProviderKind.Presentation,
        )

    fun checkUnowned(declarations: Sequence<KSDeclaration>) {
        declarations.filterIsInstance<KSPropertyDeclaration>().forEach { property ->
            if (property.type
                    .resolve()
                    .declaration.qualifiedName
                    ?.asString() in kinds
            ) {
                logger.error("Declare authoring contributions on an Authoring object.", property)
            }
        }
    }

    private fun emit(
        owner: KSClassDeclaration,
        property: KSPropertyDeclaration,
        kind: GeneratedProviderKind,
    ) {
        if (property.isMutable || !property.hasBackingField || property.isDelegated()) {
            logger.error("Use a stored val for a contribution.", property)
            return
        }
        if (generateSequence<KSDeclaration>(property) { it.parentDeclaration }.any {
                Modifier.PRIVATE in it.modifiers || Modifier.PROTECTED in it.modifiers
            }
        ) {
            logger.error("A contribution must be visible to its generated provider.", property)
            return
        }
        val obj = owner.toClassName()
        val key = property.simpleName.asString()
        val name = obj.peerClass(obj.simpleNames.joinToString("_") + "_" + key + "_Provider")
        val adapter = TypeSpec.classBuilder(name)
        if (kind == GeneratedProviderKind.ConfigurationUse) {
            adapter.superclass(TypewriterApi.GeneratedConfigurationUseProvider)
            adapter.addSuperclassConstructorParameter("%T.%N", obj, key)
        } else if (kind == GeneratedProviderKind.Rules) {
            adapter.addSuperinterface(TypewriterApi.GeneratedRulesProvider, CodeBlock.of("%T.%N", obj, key))
        } else {
            adapter.primaryConstructor(FunSpec.constructorBuilder().addParameter("runtime", TypewriterApi.PresentationRuntime).build())
            adapter.addSuperinterface(
                TypewriterApi.GeneratedPresentationProvider,
                CodeBlock.of("%T.%N.bind(runtime, %S)", obj, key, obj.canonicalName + "/" + key),
            )
        }
        val file = GeneratedFile.builder(name.packageName, name.simpleName).addType(adapter.build()).build()
        output.provide(file, name, kind, property)
    }
}

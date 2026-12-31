package com.typewritermc.events.codegen

import com.google.devtools.ksp.processing.KSPLogger
import com.google.devtools.ksp.symbol.ClassKind
import com.google.devtools.ksp.symbol.KSClassDeclaration
import com.google.devtools.ksp.symbol.Modifier
import com.squareup.kotlinpoet.ClassName
import com.squareup.kotlinpoet.CodeBlock
import com.squareup.kotlinpoet.FunSpec
import com.squareup.kotlinpoet.KModifier
import com.squareup.kotlinpoet.MAP
import com.squareup.kotlinpoet.MemberName
import com.squareup.kotlinpoet.ParameterizedTypeName
import com.squareup.kotlinpoet.ParameterizedTypeName.Companion.parameterizedBy
import com.squareup.kotlinpoet.PropertySpec
import com.squareup.kotlinpoet.STRING
import com.squareup.kotlinpoet.TypeSpec
import com.squareup.kotlinpoet.WildcardTypeName
import com.squareup.kotlinpoet.asClassName
import com.squareup.kotlinpoet.joinToCode
import com.squareup.kotlinpoet.ksp.toClassName
import com.typewritermc.codegen.GeneratedFile
import com.typewritermc.codegen.GeneratedOutput
import com.typewritermc.codegen.implements
import com.typewritermc.codegen.rawAnnotation
import com.typewritermc.types.TypewriterType
import kotlin.reflect.KClass
import com.typewritermc.codegen.TypewriterApi as Api

/**
 * Emits an `EventShape` engine part for each concrete event class or object of this compilation, found by its `Event`
 * supertype, so the runtime knows the subject of every event it can receive without reflection. Every event is a
 * Typewriter type, so it crosses engines as its catalog value; a concrete event that is not one is a build error.
 */
internal class EventShapeEmitter(
    private val output: GeneratedOutput,
    private val engineParts: EnginePartProviderProcessor,
    private val logger: KSPLogger,
) {
    private val seen = mutableSetOf<String>()

    /** Emits the shape of [declaration] when it is a concrete event whose fields resolve; rejects an event that is no Typewriter type. */
    fun emit(declaration: KSClassDeclaration) {
        if (!declaration.isEvent() || !declaration.isConcrete()) return
        // A field of a type generated in a later round resolves then; the event is shaped in that round.
        if (declaration.getAllProperties().any { it.type.resolve().isError }) return
        val name = declaration.qualifiedName?.asString() ?: return
        if (!seen.add(name)) return
        if (declaration.rawAnnotation(TypewriterType::class) == null) {
            logger.error(
                "An event is a Typewriter type, so it crosses engines as its catalog value; " +
                    "annotate `${declaration.simpleName.asString()}` with @TypewriterType.",
                declaration,
            )
            return
        }
        shape(declaration)
    }

    private fun KSClassDeclaration.isConcrete(): Boolean =
        (classKind == ClassKind.CLASS || classKind == ClassKind.OBJECT) && Modifier.ABSTRACT !in modifiers && Modifier.SEALED !in modifiers

    /** The entry a subscribed event names is what it was raised for, not whom it is about. */
    private fun identityFields(declaration: KSClassDeclaration) =
        declaration
            .getAllProperties()
            .filterNot { it.simpleName.asString() == "resource" && declaration.implements(Api.SubscribedEvent) }
            .filter { property ->
                val type = property.type.resolve().declaration as? KSClassDeclaration ?: return@filter false
                type.qualifiedName?.asString() == Api.Identity.canonicalName || type.implements(Api.Identity)
            }.toList()

    private fun shape(declaration: KSClassDeclaration) {
        val identities = identityFields(declaration)
        val explicit =
            declaration
                .getAllProperties()
                .filter { property ->
                    property.annotations.any {
                        it.annotationType
                            .resolve()
                            .declaration.qualifiedName
                            ?.asString() == Api.EventSubject.canonicalName
                    }
                }.toList()
        if (explicit.size > 1 || explicit.any { it !in identities }) {
            logger.error("An event declares at most one EventSubject, on an identity property.", declaration)
            return
        }
        val selected = explicit.singleOrNull() ?: identities.singleOrNull()
        val event = declaration.starred()
        val name = declaration.toClassName()
        val shape = ClassName(name.packageName, name.simpleNames.joinToString("") + "EventShape")
        val kClass = KClass::class.asClassName()
        val eventKClass =
            if (event is ParameterizedTypeName) {
                CodeBlock.of("%T::class as %T", name, kClass.parameterizedBy(event))
            } else {
                CodeBlock.of("%T::class", name)
            }
        val subject = selected?.let { CodeBlock.of("event.%N", it.simpleName.asString()) } ?: CodeBlock.of("null")
        val fields =
            identities
                .map { property ->
                    val role = property.simpleName.asString()
                    if (property.type.resolve().isMarkedNullable) {
                        CodeBlock.of("event.%N?.let { put(%S, it) }", role, role)
                    } else {
                        CodeBlock.of("put(%S, event.%N)", role, role)
                    }
                }.joinToCode("\n")
        val type =
            TypeSpec
                .classBuilder(shape)
                .addSuperinterface(Api.EventShape.parameterizedBy(event))
                .addProperty(
                    PropertySpec.builder("event", kClass.parameterizedBy(event), KModifier.OVERRIDE).initializer(eventKClass).build(),
                ).addProperty(
                    PropertySpec
                        .builder(
                            "identityTypes",
                            MAP.parameterizedBy(STRING, ClassName("kotlin.reflect", "KType")),
                            KModifier.OVERRIDE,
                        ).initializer(
                            "mapOf(%L)",
                            identities
                                .map {
                                    CodeBlock.of(
                                        "%S to %M<%T>()",
                                        it.simpleName.asString(),
                                        MemberName("kotlin.reflect", "typeOf"),
                                        it.type.resolve().bounded(),
                                    )
                                }.joinToCode(),
                        ).build(),
                ).apply {
                    // The only identity field's type: a source of the event is served per subject of this kind.
                    selected?.let { field ->
                        addProperty(
                            PropertySpec
                                .builder(
                                    "subjectType",
                                    kClass.parameterizedBy(WildcardTypeName.producerOf(Api.Identity)).copy(nullable = true),
                                    KModifier.OVERRIDE,
                                ).initializer("%T::class", checkNotNull(field.type.resolve().boundClass()).toClassName())
                                .build(),
                        )
                    }
                }.addFunction(
                    FunSpec
                        .builder("subject")
                        .addModifiers(KModifier.OVERRIDE)
                        .addParameter("event", event)
                        .returns(Api.Identity.copy(nullable = true))
                        .addStatement("return %L", subject)
                        .build(),
                ).addFunction(
                    FunSpec
                        .builder("identities")
                        .addModifiers(KModifier.OVERRIDE)
                        .addParameter("event", event)
                        .returns(MAP.parameterizedBy(STRING, Api.Identity))
                        .addStatement("return buildMap {\n⇥%L\n⇤}", fields)
                        .build(),
                ).build()
        if (output.write(GeneratedFile.builder(shape.packageName, shape.simpleName).addType(type).build(), declaration)) {
            engineParts.provideGenerated(shape, listOf(Api.EventShape, Api.EnginePart), declaration)
        }
    }
}

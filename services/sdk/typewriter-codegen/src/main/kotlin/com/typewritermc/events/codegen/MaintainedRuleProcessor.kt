package com.typewritermc.events.codegen

import com.google.devtools.ksp.isPrivate
import com.google.devtools.ksp.processing.KSPLogger
import com.google.devtools.ksp.processing.Resolver
import com.google.devtools.ksp.symbol.KSFunctionDeclaration
import com.google.devtools.ksp.symbol.KSType
import com.google.devtools.ksp.symbol.KSTypeParameter
import com.google.devtools.ksp.symbol.Modifier
import com.squareup.kotlinpoet.ANY
import com.squareup.kotlinpoet.ClassName
import com.squareup.kotlinpoet.CodeBlock
import com.squareup.kotlinpoet.FunSpec
import com.squareup.kotlinpoet.KModifier
import com.squareup.kotlinpoet.LIST
import com.squareup.kotlinpoet.MemberName
import com.squareup.kotlinpoet.ParameterizedTypeName.Companion.parameterizedBy
import com.squareup.kotlinpoet.PropertySpec
import com.squareup.kotlinpoet.TypeSpec
import com.squareup.kotlinpoet.asClassName
import com.squareup.kotlinpoet.joinToCode
import com.typewritermc.codegen.DefinitionReferences
import com.typewritermc.codegen.GeneratedFile
import com.typewritermc.codegen.GeneratedOutput
import com.typewritermc.codegen.TypewriterApi
import com.typewritermc.codegen.implements
import com.typewritermc.codegen.kotlinCode
import com.typewritermc.live.codegen.LiveProcessor
import com.typewritermc.live.codegen.expanded
import com.typewritermc.live.codegen.liveRuleRejection
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.codegen.SdkNames
import com.typewritermc.types.ksp.KspTypeConversionResult
import com.typewritermc.types.ksp.KspTypeGraphConverter
import com.typewritermc.types.ksp.typeDefinitionIdentity
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.TypeUse

private val maintained = ClassName("com.typewritermc.events", "MaintainedRule")
private val input = ClassName("com.typewritermc.events", "RuleInput")
private val stored = ClassName("com.typewritermc.stored", "Stored")
private val due = ClassName("com.typewritermc.stored", "Due")
private val kType = ClassName("kotlin.reflect", "KType")
private val typeOf = MemberName("kotlin.reflect", "typeOf")

/** Generates direct calls for state driven rules through the same engine part discovery used for occurrences. */
internal class MaintainedRuleProcessor(
    private val output: GeneratedOutput,
    private val engineParts: EnginePartProviderProcessor,
    private val live: LiveProcessor,
    private val logger: KSPLogger,
) {
    private val names = mutableSetOf<String>()

    fun accepts(receiver: KSType): Boolean =
        receiver.declaration.qualifiedName?.asString() in setOf("com.typewritermc.events.Values", stored.canonicalName) ||
            receiver.boundClass()?.let { it.implements(stored) || it.implements(TypewriterApi.Live) } == true

    context(resolver: Resolver)
    fun generate(function: KSFunctionDeclaration) {
        if (!validSignature(function)) return
        live.rule(function)
        val receiver = checkNotNull(function.extensionReceiver).resolve().expanded()
        val result = checkNotNull(function.returnType).resolve()
        val parameters =
            function.contextParameters.map { it.name?.asString() to it.type.resolve() } +
                function.parameters.map { it.name?.asString() to it.type.resolve() }
        val params =
            parameters.mapIndexed { index, (parameterName, type) ->
                val name = parameterName?.takeUnless { it == "_" } ?: "context$index"
                CodeBlock.of("%T(%S, %M<%T>())", input, name, typeOf, type.bounded())
            }
        val receiverType = receiver.bounded().copy(nullable = false)
        val resultType = result.bounded().copy(nullable = false)
        val prefix =
            receiver.boundClass()!!.simpleName.asString() +
                receiver.arguments.joinToString("") {
                    it.type
                        ?.resolve()
                        ?.boundClass()
                        ?.simpleName
                        ?.asString()
                        .orEmpty()
                }
        val name = ClassName(function.packageName.asString(), "${prefix}_${function.simpleName.asString()}Rule")
        if (!names.add(name.canonicalName)) {
            logger.error("Maintained rule overloads must have distinct names.", function)
            return
        }
        val args =
            function.parameters.mapIndexed { index, parameter ->
                CodeBlock.of("values[%L] as %T", index + function.contextParameters.size, parameter.type.resolve().bounded())
            }
        val contexts =
            function.contextParameters.mapIndexed { index, parameter ->
                CodeBlock.of("values[%L] as %T", index, parameter.type.resolve().bounded())
            }
        val call =
            CodeBlock.of(
                "receiver.%M(%L)",
                MemberName(function.packageName.asString(), function.simpleName.asString()),
                args.joinToCode(),
            )
        val invocation = if (contexts.isEmpty()) call else CodeBlock.of("context(%L) { %L }", contexts.joinToCode(), call)
        val resourceMatch =
            if (receiver.declaration.qualifiedName?.asString() == "com.typewritermc.events.Values") {
                resourceMatch(function, receiver) ?: return
            } else {
                null
            }
        val plan =
            TypeSpec
                .classBuilder(name)
                .addSuperinterface(maintained.parameterizedBy(receiverType, resultType))
                .addProperty(
                    PropertySpec
                        .builder("id", String::class, KModifier.OVERRIDE)
                        .initializer("%S", "${function.qualifiedName!!.asString()}@$receiverType")
                        .build(),
                ).addProperty(
                    PropertySpec
                        .builder("receiver", kType, KModifier.OVERRIDE)
                        .initializer("%M<%T>()", typeOf, receiverType)
                        .build(),
                ).addProperty(
                    PropertySpec
                        .builder("inputs", LIST.parameterizedBy(input), KModifier.OVERRIDE)
                        .initializer("listOf(%L)", params.joinToCode())
                        .build(),
                ).addProperty(
                    PropertySpec
                        .builder("result", kType, KModifier.OVERRIDE)
                        .initializer("%M<%T>()", typeOf, result.bounded())
                        .build(),
                ).apply {
                    if (resourceMatch != null) {
                        addProperty(
                            PropertySpec
                                .builder("resourceMatch", ResourceMatch::class, KModifier.OVERRIDE)
                                .initializer("%L", resourceMatch)
                                .build(),
                        )
                    }
                }.addFunction(
                    FunSpec
                        .builder("run")
                        .addModifiers(KModifier.OVERRIDE, KModifier.SUSPEND)
                        .addParameter("receiver", receiverType)
                        .addParameter("values", LIST.parameterizedBy(ANY.copy(nullable = true)))
                        .returns(resultType.copy(nullable = true))
                        .addStatement("return %L", invocation)
                        .build(),
                ).build()
        if (output.write(GeneratedFile.builder(name.packageName, name.simpleName).addType(plan).build(), function)) {
            engineParts.provideGenerated(name, listOf(maintained, TypewriterApi.EnginePart), function)
        }
    }

    private fun validSignature(function: KSFunctionDeclaration): Boolean {
        val live = checkNotNull(function.extensionReceiver).resolve().boundClass()?.implements(TypewriterApi.Live) == true
        val hidden = function.parentDeclaration != null || function.isPrivate()
        if (hidden || (!live && Modifier.SUSPEND !in function.modifiers)) {
            logger.error("A maintained rule must be a visible top level${if (live) "" else " suspend"} function.", function)
            return false
        }
        if (live) {
            liveRuleRejection(function)?.let {
                logger.error(it.message, it.at)
                return false
            }
        }
        val result = checkNotNull(function.returnType).resolve()
        val resultClass = result.boundClass()
        if (resultClass == null ||
            resultClass.qualifiedName?.asString() in setOf("kotlin.Unit", "kotlin.Nothing", TypewriterApi.Verdict.canonicalName)
        ) {
            logger.error("A maintained rule returns a value with a result policy.", function)
            return false
        }
        if (resultClass.implements(due)) {
            logger.error(
                "A maintained rule cannot return a Due, because a Due ends by itself. Store it in a transaction.",
                function,
            )
            return false
        }
        if (function.parameters.any { it.isVararg }) {
            logger.error("A maintained rule input cannot be vararg.", function)
            return false
        }
        return true
    }

    private fun resourceMatch(
        function: KSFunctionDeclaration,
        receiver: KSType,
    ): CodeBlock? {
        val resource =
            receiver.arguments
                .single()
                .type
                ?.resolve()
        if (resource == null) {
            logger.error("A Values receiver must name its resource bound.", function)
            return null
        }
        val converted = KspTypeGraphConverter().convert(resource)
        val named = (converted as? KspTypeConversionResult.Success)?.root as? TypeUse.NamedWrapper
        if (named != null) {
            val references =
                DefinitionReferences(
                    (converted as KspTypeConversionResult.Success).declarations.mapValues { SdkNames.of(it.value).definition } +
                        mapOf(
                            StandardTypes.list to StandardTypes.List::class.asClassName(),
                            StandardTypes.set to StandardTypes.Set::class.asClassName(),
                            StandardTypes.map to StandardTypes.Map::class.asClassName(),
                            StandardTypes.intRange to StandardTypes.IntRange::class.asClassName(),
                            StandardTypes.BoundPath.id to StandardTypes.BoundPath::class.asClassName(),
                        ),
                )
            return context(references) { CodeBlock.of("%T.TypeWrapper(%L)", ResourceMatch::class, named.value.kotlinCode()) }
        } else {
            fun open(type: KSType): Boolean =
                type.declaration is KSTypeParameter ||
                    type.arguments.any { it.type == null || open(it.type!!.resolve()) }
            if (!open(resource)) {
                logger.error("A Values receiver must have a valid resource type.", function)
                return null
            }
            val definition = resource.boundClass()?.typeDefinitionIdentity()
            if (definition == null) {
                logger.error("A Values receiver must name a resource declaration.", function)
                return null
            }
            return CodeBlock.of(
                "%T.DefinitionWrapper(%T.id)",
                ResourceMatch::class,
                SdkNames.of(resource.boundClass()!!).definition,
            )
        }
    }
}

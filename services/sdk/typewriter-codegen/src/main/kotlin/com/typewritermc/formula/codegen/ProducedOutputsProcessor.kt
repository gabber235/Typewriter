package com.typewritermc.formula.codegen

import com.google.devtools.ksp.KSApiFeatures
import com.google.devtools.ksp.getDeclaredProperties
import com.google.devtools.ksp.processing.KSPLogger
import com.google.devtools.ksp.processing.Resolver
import com.google.devtools.ksp.symbol.KSAnnotated
import com.google.devtools.ksp.symbol.KSClassDeclaration
import com.google.devtools.ksp.symbol.KSDeclaration
import com.google.devtools.ksp.symbol.KSFunctionDeclaration
import com.google.devtools.ksp.symbol.KSPropertyDeclaration
import com.google.devtools.ksp.symbol.KSType
import com.google.devtools.ksp.symbol.KSValueParameter
import com.google.devtools.ksp.validate
import com.squareup.kotlinpoet.ClassName
import com.squareup.kotlinpoet.CodeBlock
import com.squareup.kotlinpoet.FunSpec
import com.squareup.kotlinpoet.KModifier
import com.squareup.kotlinpoet.MemberName
import com.squareup.kotlinpoet.ParameterizedTypeName.Companion.parameterizedBy
import com.squareup.kotlinpoet.PropertySpec
import com.squareup.kotlinpoet.TypeSpec
import com.typewritermc.codegen.GeneratedFile
import com.typewritermc.codegen.GeneratedOutput
import com.typewritermc.codegen.argument
import com.typewritermc.codegen.getSymbolsWithAnnotation
import com.typewritermc.codegen.implements
import com.typewritermc.codegen.isType
import com.typewritermc.codegen.rawAnnotation
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.formula.Produces
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.codegen.SdkNames
import com.typewritermc.codegen.TypewriterApi as Api

/**
 * Emits for each resource type with `@Produces` links an `XOutputs` object, which holds a typed output per declared type,
 * and the dynamic provider that registers them on those links.
 */
internal class ProducedOutputsProcessor(
    private val output: GeneratedOutput,
    private val logger: KSPLogger,
    private val apiFeatures: KSApiFeatures,
) {
    /** Processes the resource types of this round whose annotated links all resolve, and returns the symbols to defer. */
    fun process(resolver: Resolver): List<KSAnnotated> {
        val symbols = resolver.getSymbolsWithAnnotation(Produces::class).toList()
        val owned = symbols.groupBy { it.property()?.parentDeclaration as? KSClassDeclaration }
        return owned.flatMap { (owner, annotated) ->
            val links = annotated.mapNotNull { it.property() }.distinctBy { it.simpleName.asString() }
            when {
                owner == null -> {
                    annotated.forEach { logger.error(NOT_LINKS, it) }
                    emptyList()
                }

                links.all { it.validate(apiFeatures = apiFeatures) } -> {
                    provide(owner, links)
                    emptyList()
                }

                else -> {
                    annotated
                }
            }
        }
    }

    private fun provide(
        owner: KSClassDeclaration,
        links: List<KSPropertyDeclaration>,
    ) {
        val fields = links.map { link -> link to (link.outputs(owner) ?: return) }
        val outputs = fields.flatMap { (link, declared) -> declared.map { link to it } }.groupBy { (_, declared) -> declared.name }
        outputs.values.forEach { same ->
            val (_, first) = same.first()
            val (link, other) = same.firstOrNull { (_, declared) -> declared.type != first.type } ?: return@forEach
            val types = "${first.type.canonicalName} on other links and ${other.type.canonicalName} here"
            logger.error("The output ${first.name} is $types.", link)
            return
        }
        val names = SdkNames.of(owner)
        val provider = ClassName(names.outputs.packageName, "${names.outputs.simpleName}GeneratedDynamicProvider")
        val file =
            GeneratedFile
                .builder(names.outputs.packageName, names.outputs.simpleName)
                .addType(handles(names.outputs, outputs.values.map { it.first().second }))
                .addType(registration(provider, names, fields))
                .build()
        output.provide(file, provider, GeneratedProviderKind.Dynamic, owner)
    }

    /** What this link field of [owner] declares, or null after reporting why it cannot. */
    private fun KSPropertyDeclaration.outputs(owner: KSClassDeclaration): List<DeclaredOutput>? {
        if (!owner.implements(Resource::class) || !type.resolve().holdsLinks()) {
            logger.error(NOT_LINKS, this)
            return null
        }
        val annotation = checkNotNull(rawAnnotation(Produces::class))
        val declared =
            listOf("outputs" to false, "optional" to true).flatMap { (argument, optional) ->
                (annotation.argument(argument) as? List<*>).orEmpty().map { type ->
                    val declaration = (type as? KSType)?.declaration as? KSClassDeclaration
                    if (declaration == null ||
                        declaration.rawAnnotation(TypewriterType::class) == null ||
                        declaration.typeParameters.isNotEmpty()
                    ) {
                        logger.error("An output must be a @TypewriterType class without type parameters.", this)
                        return null
                    }
                    DeclaredOutput(declaration, optional)
                }
            }
        val twice = declared.groupBy(DeclaredOutput::name).entries.firstOrNull { it.value.size > 1 }
        if (twice != null) {
            logger.error("These links produce ${twice.key} twice.", this)
            return null
        }
        return declared
    }

    private fun handles(
        name: ClassName,
        outputs: List<DeclaredOutput>,
    ): TypeSpec =
        TypeSpec
            .objectBuilder(name)
            .addProperties(
                outputs.map { declared ->
                    PropertySpec
                        .builder(declared.name, Api.Output.parameterizedBy(declared.type))
                        .initializer("%T(%S, %M<%T>())", Api.Output, declared.name, TYPE_OF, declared.type)
                        .build()
                },
            ).build()

    private fun registration(
        provider: ClassName,
        names: SdkNames,
        fields: List<Pair<KSPropertyDeclaration, List<DeclaredOutput>>>,
    ): TypeSpec {
        val body = CodeBlock.builder()
        fields.forEach { (link, declared) ->
            body.beginControlFlow("produces(%T.%N)", names.fields, link.simpleName.asString())
            declared.forEach { output ->
                val type = CodeBlock.of("%T.id.%M()", output.definition, USE)
                body.addStatement("field(%S, %L)", output.name, if (output.optional) CodeBlock.of("%L.%M()", type, NULLABLE) else type)
            }
            body.endControlFlow()
        }
        return TypeSpec
            .classBuilder(provider)
            .addSuperinterface(Api.GeneratedDynamicProvider)
            .addFunction(
                FunSpec
                    .builder("register")
                    .addModifiers(KModifier.OVERRIDE)
                    .receiver(Api.Dynamics)
                    .addCode(body.build())
                    .build(),
            ).build()
    }

    private class DeclaredOutput(
        declaration: KSClassDeclaration,
        val optional: Boolean,
    ) {
        private val names = SdkNames.of(declaration)
        val name: String = declaration.simpleName.asString().replaceFirstChar(Char::lowercase)
        val type: ClassName = names.source
        val definition: ClassName = names.definition
    }

    private companion object {
        const val NOT_LINKS = "Only a link field of a resource type produces outputs."
        val TYPE_OF = MemberName("kotlin.reflect", "typeOf")
        val USE = MemberName("com.typewritermc.types", "use", isExtension = true)
        val NULLABLE = MemberName("com.typewritermc.types", "nullable", isExtension = true)
    }
}

/** The annotated property, which KSP can also give as the constructor parameter that declares it. */
private fun KSAnnotated.property(): KSPropertyDeclaration? =
    when (this) {
        is KSPropertyDeclaration -> {
            this
        }

        is KSValueParameter -> {
            val owner = (parent as? KSFunctionDeclaration)?.parentDeclaration as? KSClassDeclaration
            owner?.getDeclaredProperties()?.firstOrNull { it.simpleName.asString() == name?.asString() }
        }

        else -> {
            null
        }
    }

/** Whether a value of this type is a link, a record that stores one, or a collection of either. */
private fun KSType.holdsLinks(within: Set<KSDeclaration> = emptySet()): Boolean {
    val record = declaration as? KSClassDeclaration
    if (record == null || record in within) return false
    if (record isType Api.Ref) return true
    if (record.rawAnnotation(TypewriterType::class) != null) {
        return record.getDeclaredProperties().any { it.type.resolve().holdsLinks(within + record) }
    }
    return arguments.any { it.type?.resolve()?.holdsLinks(within) == true }
}

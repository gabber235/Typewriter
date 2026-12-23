package com.typewritermc.live.codegen

import com.google.devtools.ksp.getDeclaredProperties
import com.google.devtools.ksp.processing.KSPLogger
import com.google.devtools.ksp.processing.Resolver
import com.google.devtools.ksp.symbol.KSClassDeclaration
import com.google.devtools.ksp.symbol.KSType
import com.google.devtools.ksp.symbol.KSTypeReference
import com.google.devtools.ksp.symbol.KSValueParameter
import com.google.devtools.ksp.symbol.Modifier
import com.squareup.kotlinpoet.ClassName
import com.squareup.kotlinpoet.CodeBlock
import com.squareup.kotlinpoet.FunSpec
import com.squareup.kotlinpoet.KModifier
import com.squareup.kotlinpoet.LIST
import com.squareup.kotlinpoet.MemberName
import com.squareup.kotlinpoet.ParameterizedTypeName.Companion.parameterizedBy
import com.squareup.kotlinpoet.PropertySpec
import com.squareup.kotlinpoet.TypeName
import com.squareup.kotlinpoet.TypeSpec
import com.squareup.kotlinpoet.joinToCode
import com.squareup.kotlinpoet.ksp.toClassName
import com.squareup.kotlinpoet.ksp.toTypeName
import com.typewritermc.codegen.GeneratedFile
import com.typewritermc.codegen.GeneratedOutput
import com.typewritermc.codegen.TypewriterApi
import com.typewritermc.codegen.argument
import com.typewritermc.codegen.implements
import com.typewritermc.codegen.listCode
import com.typewritermc.codegen.rawAnnotation
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.events.codegen.EnginePartProviderProcessor
import com.typewritermc.formula.codegen.code
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.catalog.referencedDefinitions
import com.typewritermc.types.codegen.DefinitionOwners
import com.typewritermc.types.ksp.KspSignatureConversion
import com.typewritermc.types.ksp.KspTypeGraphConverter
import com.typewritermc.types.qualified
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import skirout.editor.v1.type_catalog.TypeDefinitionId
import kotlin.uuid.Uuid

private val typeOf = MemberName("kotlin.reflect", "typeOf")

/**
 * Generates what a live record needs beside itself: a named key such as `HealthKey(player = ...)`, the shape an engine
 * addresses its values by, and the function formulas read it through.
 *
 * The first key is the reader's receiver and any other identity of a running game fills from scope. A key that names
 * content is an argument, since scope cannot tell which entry is meant.
 */
internal class LiveProcessor(
    private val output: GeneratedOutput,
    private val owners: DefinitionOwners,
    private val logger: KSPLogger,
    private val engineParts: EnginePartProviderProcessor,
) {
    private val seen = mutableSetOf<String>()

    context(resolver: Resolver)
    fun record(type: KSClassDeclaration) {
        if (!type.implements(TypewriterApi.Live) || !seen.add(type.qualifiedName?.asString() ?: return)) return
        val written = type.rawAnnotation(TypewriterType::class)?.argument("id") as? String
        val id = written?.let(Uuid::parseOrNull)
        // A malformed id is reported where every Typewriter type's id is checked.
        if (written != null && id == null) return
        if (id == null || type.typeParameters.isNotEmpty() || Modifier.DATA !in type.modifiers) {
            logger.error("A live value must be a concrete data class with a Typewriter type id.", type)
            return
        }
        val keys = type.liveKeys()
        if (!accepts(type, keys)) return
        val fields =
            type.primaryConstructor
                ?.parameters
                .orEmpty()
                .minus(keys.toSet())
        val record = LiveRecord(type, type.toClassName(), id.toHexString(), keys, fields)
        writeKey(record)
        writeShape(record)
        writeReader(record)
    }

    /** Whether [type] with these [keys] can be a live value. Reports why not. */
    private fun accepts(
        type: KSClassDeclaration,
        keys: List<KSValueParameter>,
    ): Boolean {
        // A value is told changed by comparing it with the one before, which a write to either would falsify.
        val changing = type.getDeclaredProperties().filter { it.isMutable }.toList()
        val stranger = keys.firstOrNull { !it.type.resolve().isIdentity() }
        when {
            type.implements(TypewriterApi.Stored) -> logger.error("A value is either live or stored.", type)
            changing.isNotEmpty() -> changing.forEach { logger.error("A live value is a snapshot, so its properties must be val.", it) }
            keys.isEmpty() -> logger.error("A live value needs a @Key field that says whose value it is.", type)
            stranger != null -> logger.error("A live key must be one identity.", stranger)
            else -> return true
        }
        return false
    }

    private fun writeKey(record: LiveRecord) {
        val function =
            FunSpec
                .builder(record.keyFunction.simpleName)
                .addKdoc("The live [%T] of these keys.", record.name)
                .returns(TypewriterApi.LiveKey.parameterizedBy(record.name))
        record.keys.forEach { function.addParameter(it.fieldName, it.type.toTypeName()) }
        function.addStatement(
            "return %T(%S, mapOf(%L))",
            TypewriterApi.LiveKey,
            record.id,
            record.keys.map { CodeBlock.of("%S to %N", it.fieldName, it.fieldName) }.joinToCode(),
        )
        val file = GeneratedFile.builder(record.name.packageName, record.keyFunction.simpleName).addFunction(function.build()).build()
        output.write(file, record.type)
    }

    private fun writeShape(record: LiveRecord) {
        val shape = ClassName(record.name.packageName, record.name.simpleName + "LiveShape")

        fun property(
            name: String,
            type: TypeName,
            value: CodeBlock,
        ) = PropertySpec.builder(name, type, KModifier.OVERRIDE).initializer(value).build()
        val inputs =
            record.keys
                .map { CodeBlock.of("%T(%S, %M<%T>())", TypewriterApi.RuleInput, it.fieldName, typeOf, it.type.toTypeName()) }
                .joinToCode()
        val body =
            TypeSpec
                .classBuilder(shape)
                .addSuperinterface(TypewriterApi.LiveShape.parameterizedBy(record.name))
                .addProperty(property("type", ClassName("kotlin.reflect", "KType"), CodeBlock.of("%M<%T>()", typeOf, record.name)))
                .addProperty(property("declaration", ClassName("kotlin", "String"), CodeBlock.of("%S", record.id)))
                .addProperty(property("inputs", LIST.parameterizedBy(TypewriterApi.RuleInput), CodeBlock.of("listOf(%L)", inputs)))
                .addFunction(
                    FunSpec
                        .builder("key")
                        .addModifiers(KModifier.OVERRIDE)
                        .addParameter("value", record.name)
                        .returns(TypewriterApi.LiveKey.parameterizedBy(record.name))
                        .addStatement(
                            "return %M(%L)",
                            record.keyFunction,
                            record.keys.map { CodeBlock.of("%N = value.%N", it.fieldName, it.fieldName) }.joinToCode(),
                        ).build(),
                ).build()
        if (output.write(GeneratedFile.builder(shape.packageName, shape.simpleName).addType(body).build(), record.type)) {
            engineParts.provideGenerated(shape, listOf(TypewriterApi.LiveShape, TypewriterApi.EnginePart), record.type)
        }
    }

    context(resolver: Resolver)
    private fun writeReader(record: LiveRecord) {
        // One field is the value itself, several read as the record, and none says only that the value exists.
        val result: KSTypeReference =
            when (record.fields.size) {
                0 -> resolver.createKSTypeReferenceFromKSType(resolver.builtIns.booleanType)
                1 -> record.fields.single().type
                else -> resolver.createKSTypeReferenceFromKSType(record.type.asStarProjectedType())
            }
        val typeOwner = TypeDefinitionId.qualified("formula", "${record.name.canonicalName}.live")
        val conversion =
            KspTypeGraphConverter().convertSignature(record.type, typeOwner, record.keys.map { it.type } + result) { problems ->
                problems.forEach { logger.error(it.toString(), record.type) }
            } ?: return
        val signature = record.signature(conversion)
        val referenced =
            (signature.context.map { it.type } + signature.parameters.map { it.type } + signature.result)
                .flatMapTo(linkedSetOf()) { it.referencedDefinitions() }
        val references = owners.references(conversion.declarations, referenced, record.type) ?: return
        val reader = ClassName(record.name.packageName, record.name.simpleName + "GeneratedLiveReader")
        val function =
            context(references) {
                CodeBlock.of("%M(%S, signature) { arguments ->\n⇥%L\n⇤}", TypewriterApi.liveReader, record.readerName, record.read())
            }
        val body =
            TypeSpec
                .classBuilder(reader)
                .addSuperinterface(TypewriterApi.GeneratedFormulaProvider)
                .addProperty(
                    PropertySpec
                        .builder("signature", FunctionTypeTemplate::class, KModifier.PRIVATE)
                        .initializer(context(references) { signature.code() })
                        .build(),
                ).addProperty(
                    PropertySpec
                        .builder("functions", LIST.parameterizedBy(TypewriterApi.FormulaFunction), KModifier.OVERRIDE)
                        .initializer(listOf(function).listCode())
                        .build(),
                ).build()
        output.provide(
            GeneratedFile.builder(reader.packageName, reader.simpleName).addType(body).build(),
            reader,
            GeneratedProviderKind.Formula,
            record.type,
        )
    }

    private fun KSType.isIdentity(): Boolean =
        !isMarkedNullable && (
            declaration.qualifiedName?.asString() == TypewriterApi.Identity.canonicalName ||
                (declaration as? KSClassDeclaration)?.implements(TypewriterApi.Identity) == true
        )
}

/** The keys of a live record in declared order. */
internal fun KSClassDeclaration.liveKeys(): List<KSValueParameter> =
    primaryConstructor?.parameters.orEmpty().filter { parameter ->
        parameter.annotations.any {
            it.annotationType
                .resolve()
                .declaration.qualifiedName
                ?.asString() == TypewriterApi.Key.canonicalName
        }
    }

private val KSValueParameter.fieldName: String get() = checkNotNull(name).asString()

/** One live record and the names generated from it. */
private class LiveRecord(
    val type: KSClassDeclaration,
    val name: ClassName,
    val id: String,
    val keys: List<KSValueParameter>,
    val fields: List<KSValueParameter>,
) {
    val keyFunction = MemberName(name.packageName, name.simpleName + "Key")
    val readerName: String = name.simpleName.replaceFirstChar { it.lowercase() }

    /** The keys scope fills, then the keys a call passes. */
    private val filled = keys.filterIndexed { index, key -> index == 0 || !key.namesContent() }
    private val passed = keys - filled.toSet()

    private fun KSValueParameter.namesContent(): Boolean =
        type
            .resolve()
            .declaration.qualifiedName
            ?.asString() == TypewriterApi.ResourceIdentity.canonicalName

    fun signature(conversion: KspSignatureConversion): FunctionTypeTemplate {
        fun slots(from: List<KSValueParameter>) =
            from.map { FunctionParameterTemplate(name = it.fieldName, type = conversion.positions[keys.indexOf(it)]) }
        return FunctionTypeTemplate(context = slots(filled), parameters = slots(passed), result = conversion.positions.last())
    }

    /** The reader's body: build the key from the call's arguments, read it, and give the value the result asks for. */
    fun read(): CodeBlock {
        fun argument(key: KSValueParameter): CodeBlock {
            val position = (filled + passed).indexOf(key)
            val slot = if (key in filled) "context[${filled.indexOf(key)}]" else "parameters[${passed.indexOf(key)}]"
            return CodeBlock.of(
                "%N = intoKotlin(arguments[%L], signature.%L.type) as %T",
                key.fieldName,
                position,
                slot,
                key.type.toTypeName(),
            )
        }
        val key = CodeBlock.of("%M(%L)", keyFunction, keys.map(::argument).joinToCode())
        val value =
            when (fields.size) {
                0 -> CodeBlock.of("%M(%L)", TypewriterApi.liveExists, key)
                1 -> CodeBlock.of("%M(%L).%N", TypewriterApi.livePresent, key, fields.single().fieldName)
                else -> CodeBlock.of("%M(%L)", TypewriterApi.livePresent, key)
            }
        return CodeBlock.of("fromKotlin(%L, signature.result)", value)
    }
}

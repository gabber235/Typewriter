package com.typewritermc.stored.codegen

import com.google.devtools.ksp.ApiFeatures
import com.google.devtools.ksp.processing.KSPLogger
import com.google.devtools.ksp.processing.Resolver
import com.google.devtools.ksp.symbol.KSAnnotated
import com.google.devtools.ksp.symbol.KSClassDeclaration
import com.google.devtools.ksp.symbol.KSFunctionDeclaration
import com.google.devtools.ksp.symbol.KSType
import com.google.devtools.ksp.symbol.KSValueParameter
import com.google.devtools.ksp.symbol.Modifier
import com.google.devtools.ksp.validate
import com.squareup.kotlinpoet.AnnotationSpec
import com.squareup.kotlinpoet.ClassName
import com.squareup.kotlinpoet.CodeBlock
import com.squareup.kotlinpoet.FunSpec
import com.squareup.kotlinpoet.KModifier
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
import com.typewritermc.codegen.rawAnnotation
import com.typewritermc.events.codegen.EnginePartProviderProcessor
import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterType
import skirout.editor.v1.type_catalog.ValuePath
import java.util.UUID
import kotlin.uuid.Uuid

private const val PACKAGE = "com.typewritermc.stored"
private val stored = ClassName(PACKAGE, "Stored")
private val owner = ClassName(PACKAGE, "Owner")
private val place = ClassName(PACKAGE, "Place")
private val declared = ClassName(PACKAGE, "Declaration", "Declared")
private val root = MemberName("com.typewritermc.authoring", "root")
private val settable = ClassName(PACKAGE, "Settable")

/** Lowers typed stored records to keyed addresses and transaction functions to portable call records. */
internal class StoredProcessor(
    private val output: GeneratedOutput,
    private val logger: KSPLogger,
    private val apiFeatures: ApiFeatures,
    private val engineParts: EnginePartProviderProcessor,
) {
    private val calls = mutableSetOf<String>()
    private val seen = mutableSetOf<String>()

    fun process(resolver: Resolver): List<KSAnnotated> {
        val deferred = mutableListOf<KSAnnotated>()
        resolver.getSymbolsWithAnnotation("$PACKAGE.Transaction").filterIsInstance<KSFunctionDeclaration>().forEach { function ->
            if (!function.validate(apiFeatures = apiFeatures)) {
                deferred += function
            } else {
                transaction(function)
            }
        }
        return deferred
    }

    private fun KSClassDeclaration.validStoredRecord(id: String) =
        Uuid.parseOrNull(id) != null && typeParameters.isEmpty() && Modifier.DATA in modifiers

    /** One key of a stored value in generated code: a parameter of its accessor, and how that and a row give the key. */
    private class StoredKey(
        val name: String,
        val type: TypeName,
        val argument: CodeBlock,
        val field: CodeBlock,
    )

    /** [key] as generated code names it, or null after reporting that it is neither an identity nor a set of them. */
    private fun storedKey(key: KSValueParameter): StoredKey? {
        val value = key.type.resolve()
        val group = value.declaration.qualifiedName?.asString() == "kotlin.collections.Set"
        val identity =
            if (group) {
                value.arguments
                    .singleOrNull()
                    ?.type
                    ?.resolve()
            } else {
                value
            }
        if (value.isMarkedNullable || identity?.isIdentity() != true) {
            logger.error("A stored key must be an identity or a set of identities.", key)
            return null
        }
        val name = key.fieldName()
        val kind = owner.nestedClass(if (group) "Group" else "One")
        val copy = if (group) ".toSet()" else ""
        return StoredKey(
            name,
            value.toTypeName(),
            argument = CodeBlock.of("%S to %T(%N%L)", name, kind, name, copy),
            field = CodeBlock.of("%S to %T(row.%N%L)", name, kind, name, copy),
        )
    }

    fun record(type: KSClassDeclaration) {
        if (!type.implements(stored) || type.rawAnnotation(TypewriterRecordContract::class) != null) return
        if (!seen.add(type.qualifiedName?.asString() ?: return)) return
        val id = type.rawAnnotation(TypewriterType::class)?.argument("id") as? String
        if (id == null || !type.validStoredRecord(id)) {
            logger.error("A stored value must be a concrete data class with a Typewriter type id.", type)
            return
        }
        val record = type.toClassName()
        val name = record.simpleName.replaceFirstChar { it.lowercase() }
        val accessor = FunSpec.builder(name).returns(settable.parameterizedBy(record))
        val keys =
            type.primaryConstructor?.parameters.orEmpty().filter { parameter ->
                parameter.annotations.any {
                    it.annotationType
                        .resolve()
                        .declaration.qualifiedName
                        ?.asString() == "$PACKAGE.Key"
                }
            }
        val storedKeys = keys.map { storedKey(it) ?: return }
        val arguments = storedKeys.map { it.argument }
        val fields = storedKeys.map { it.field }
        storedKeys.forEach { accessor.addParameter(it.name, it.type) }
        accessor.addStatement(
            "return %T(%T(%T(%S), mapOf(%L), %T.%M)) { row -> mapOf(%L) }",
            settable,
            place,
            declared,
            Uuid.parse(id).toHexString(),
            arguments.joinToCode(),
            ValuePath::class,
            root,
            fields.joinToCode(),
        )
        output.write(GeneratedFile.builder(record.packageName, record.simpleName + "Storage").addFunction(accessor.build()).build(), type)
        val shape = ClassName(record.packageName, record.simpleName + "StoredShape")
        val shapeContract = ClassName(PACKAGE, "StoredShape")
        val keysType = ClassName(PACKAGE, "Keys")
        val typeOf = MemberName("kotlin.reflect", "typeOf")
        val shapeType =
            TypeSpec
                .classBuilder(shape)
                .addSuperinterface(shapeContract.parameterizedBy(record))
                .addProperty(
                    PropertySpec
                        .builder(
                            "declaration",
                            ClassName(PACKAGE, "Declaration"),
                            KModifier.OVERRIDE,
                        ).initializer("%T(%S)", declared, Uuid.parse(id).toHexString())
                        .build(),
                ).addProperty(
                    PropertySpec
                        .builder(
                            "type",
                            ClassName("kotlin.reflect", "KType"),
                            KModifier.OVERRIDE,
                        ).initializer("%M<%T>()", typeOf, record)
                        .build(),
                ).addProperty(
                    PropertySpec
                        .builder(
                            "inputs",
                            ClassName("kotlin.collections", "List").parameterizedBy(ClassName("com.typewritermc.events", "RuleInput")),
                            KModifier.OVERRIDE,
                        ).initializer(
                            "listOf(%L)",
                            keys
                                .map { key ->
                                    CodeBlock.of(
                                        "%T(%S, %M<%T>())",
                                        ClassName("com.typewritermc.events", "RuleInput"),
                                        key.fieldName(),
                                        typeOf,
                                        key.type.toTypeName(),
                                    )
                                }.joinToCode(),
                        ).build(),
                ).addFunction(
                    FunSpec
                        .builder("keys")
                        .addModifiers(KModifier.OVERRIDE)
                        .addParameter("value", record)
                        .returns(keysType)
                        .addStatement("val row = value")
                        .addStatement("return mapOf(%L)", fields.joinToCode())
                        .build(),
                ).addFunction(
                    FunSpec
                        .builder("address")
                        .addModifiers(KModifier.OVERRIDE)
                        .addParameter("keys", keysType)
                        .returns(place)
                        .addStatement(
                            "require(keys.keys == setOf<String>(%L))",
                            keys.map { CodeBlock.of("%S", it.fieldName()) }.joinToCode(),
                        ).addStatement(
                            "return %T(%T(%S), keys, %T.%M)",
                            place,
                            declared,
                            Uuid.parse(id).toHexString(),
                            ValuePath::class,
                            root,
                        ).build(),
                ).build()
        output.write(GeneratedFile.builder(record.packageName, shape.simpleName).addType(shapeType).build(), type)
        engineParts.provideGenerated(shape, listOf(shapeContract, TypewriterApi.EnginePart), type)
    }

    private fun KSType.isIdentity(): Boolean =
        !isMarkedNullable && (
            declaration.qualifiedName?.asString() == TypewriterApi.Identity.canonicalName ||
                (declaration as? KSClassDeclaration)?.implements(TypewriterApi.Identity) == true
        )

    private fun KSFunctionDeclaration.invalidTransactionSignature() =
        this.parentDeclaration != null || this.extensionReceiver != null || this.typeParameters.isNotEmpty() ||
            Modifier.SUSPEND in this.modifiers || Modifier.PRIVATE in this.modifiers ||
            this.returnType
                ?.resolve()
                ?.declaration
                ?.qualifiedName
                ?.asString() != "kotlin.Unit"

    private fun transaction(function: KSFunctionDeclaration) {
        val context =
            function.contextParameters
                .singleOrNull()
                ?.type
                ?.resolve()
        val guarded =
            when (context?.declaration?.qualifiedName?.asString()) {
                "$PACKAGE.WriteContext" -> {
                    false
                }

                "$PACKAGE.GuardedTransaction" -> {
                    true
                }

                else -> {
                    logger.error("A transaction requires one WriteContext or GuardedTransaction context parameter.", function)
                    return
                }
            }
        if (context.isMarkedNullable || function.invalidTransactionSignature()) {
            logger.error("A transaction must be a visible top level function returning Unit with concrete inputs.", function)
            return
        }
        val name = function.simpleName.asString()
        val call = name.replaceFirstChar { it.uppercase() }
        val pkg = function.packageName.asString()
        if (function.parameters.any { it.isVararg }) {
            logger.error("A transaction must have fixed inputs without varargs.", function)
            return
        }
        if (!calls.add("$pkg.$call")) {
            logger.error("Transaction names must be unique within a package.", function)
            return
        }
        val guardedType = ClassName(PACKAGE, if (guarded) "GuardedWrite" else "Write")
        val type = if (function.parameters.isEmpty()) TypeSpec.objectBuilder(call) else TypeSpec.classBuilder(call)
        val constructor = FunSpec.constructorBuilder()
        val args =
            function.parameters.map { parameter ->
                val field = parameter.fieldName()
                val kotlinType = parameter.type.toTypeName()
                constructor.addParameter(field, kotlinType)
                type.addProperty(PropertySpec.builder(field, kotlinType).initializer("%N", field).build())
                CodeBlock.of("this@%N.%N", call, field)
            }
        if (args.isNotEmpty()) type.addModifiers(KModifier.DATA).primaryConstructor(constructor.build())
        val id = UUID.nameUUIDFromBytes("typewriter.transaction.${function.qualifiedName!!.asString()}".toByteArray())
        type
            .addAnnotation(AnnotationSpec.builder(TypewriterType::class).addMember("id = %S", id.toString()).build())
            .addSuperinterface(guardedType)
            .addFunction(
                FunSpec
                    .builder("run")
                    .addModifiers(KModifier.OVERRIDE)
                    .receiver(context.toTypeName())
                    .addStatement("context(this) { %M(%L) }", MemberName(pkg, name), args.joinToCode())
                    .build(),
            )
        output.write(GeneratedFile.builder(pkg, call).addType(type.build()).build(), function)
    }

    private fun KSValueParameter.fieldName() = checkNotNull(name).asString()
}

package com.typewritermc.live.codegen

import com.google.devtools.ksp.getClassDeclarationByName
import com.google.devtools.ksp.getDeclaredProperties
import com.google.devtools.ksp.processing.KSPLogger
import com.google.devtools.ksp.processing.Resolver
import com.google.devtools.ksp.symbol.KSClassDeclaration
import com.google.devtools.ksp.symbol.KSDeclaration
import com.google.devtools.ksp.symbol.KSFunctionDeclaration
import com.google.devtools.ksp.symbol.KSType
import com.google.devtools.ksp.symbol.KSTypeAlias
import com.google.devtools.ksp.symbol.KSValueParameter
import com.google.devtools.ksp.symbol.Modifier
import com.google.devtools.ksp.symbol.Variance
import com.squareup.kotlinpoet.ClassName
import com.squareup.kotlinpoet.CodeBlock
import com.squareup.kotlinpoet.FunSpec
import com.squareup.kotlinpoet.KModifier
import com.squareup.kotlinpoet.LIST
import com.squareup.kotlinpoet.MemberName
import com.squareup.kotlinpoet.NOTHING
import com.squareup.kotlinpoet.ParameterSpec
import com.squareup.kotlinpoet.ParameterizedTypeName.Companion.parameterizedBy
import com.squareup.kotlinpoet.PropertySpec
import com.squareup.kotlinpoet.STAR
import com.squareup.kotlinpoet.TypeName
import com.squareup.kotlinpoet.TypeSpec
import com.squareup.kotlinpoet.joinToCode
import com.typewritermc.codegen.GeneratedFile
import com.typewritermc.codegen.GeneratedOutput
import com.typewritermc.codegen.TypewriterApi
import com.typewritermc.codegen.implements
import com.typewritermc.codegen.isType
import com.typewritermc.codegen.listCode
import com.typewritermc.codegen.rawAnnotation
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.events.codegen.EnginePartProviderProcessor
import com.typewritermc.events.codegen.bounded
import com.typewritermc.formula.codegen.code
import com.typewritermc.imprint.COMMON_SOURCE_PART
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.catalog.referencedDefinitions
import com.typewritermc.types.codegen.DefinitionOwners
import com.typewritermc.types.codegen.SdkNames
import com.typewritermc.types.codegen.isResolvedTypeGraph
import com.typewritermc.types.ksp.KspSignatureConversion
import com.typewritermc.types.ksp.KspTypeGraphConverter
import com.typewritermc.types.qualified
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import skirout.editor.v1.type_catalog.TypeDefinitionId

private val typeOf = MemberName("kotlin.reflect", "typeOf")

/** The parts every Realm loads: the common part of an extension, and the only part of any other artifact. */
private val REALM_SOURCE_PARTS = setOf(COMMON_SOURCE_PART, "main")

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
    private val sourcePart: String,
) {
    private val seen = mutableSetOf<String>()

    /** The ids of the generic live types whose shape, and whose reader, this source part has. */
    private val shapes = mutableSetOf<String>()
    private val readers = mutableSetOf<String>()

    context(resolver: Resolver)
    fun record(type: KSClassDeclaration) {
        if (!type.implements(TypewriterApi.Live) || !seen.add(type.qualifiedName?.asString() ?: return)) return
        val generic = type.typeParameters.isNotEmpty()
        val id = type.typeId()
        // A malformed id is reported where every Typewriter type's id is checked.
        if (id == null && type.rawAnnotation(TypewriterType::class) != null) return
        if ((id == null && !generic) || Modifier.DATA !in type.modifiers) {
            logger.error("A live value must be a concrete data class with a Typewriter type id.", type)
            return
        }
        // A generic type is no live type until its type parameters are filled in.
        if (!accepts(type, type.liveKeys()) || generic) return
        val record = LiveRecord(LiveType(type, type.asStarProjectedType()), type.packageName.asString(), type)
        writeKey(record)
        writeShape(record)
        writeReader(record)
    }

    /**
     * Generates how formulas read the generic live type [alias] stands for. Only the common part of an extension is on
     * every Realm, so an alias in another part is refused: its reader could be missing where formulas are checked.
     */
    context(resolver: Resolver)
    fun alias(alias: KSTypeAlias) {
        if (alias.typeParameters.isNotEmpty()) return
        val type = alias.type.resolve().liveType() ?: return
        val id = type.id?.takeIf { type.generic && !type.watched && !type.shown && type.type.isResolvedTypeGraph() } ?: return
        if (!seen.add(checkNotNull(alias.qualifiedName).asString())) return
        val refusal = type.refusal ?: hidden(type, alias)
        when {
            refusal != null -> logger.error(refusal, alias)
            readers.add(id) -> writeReader(LiveRecord(type, alias.packageName.asString(), alias))
        }
    }

    private fun hidden(
        type: LiveType,
        alias: KSTypeAlias,
    ): String? {
        if (sourcePart in REALM_SOURCE_PARTS) return null
        return "Formulas know a ${type.name} by its alias, and a Realm can be without the $sourcePart source part. " +
            "Move ${alias.simpleName.asString()} to the $COMMON_SOURCE_PART source part."
    }

    /**
     * Generates how an engine addresses the values of the generic live types [rule] names, once each. An engine takes
     * one of two source parts that name the same type.
     */
    context(resolver: Resolver)
    fun rule(rule: KSFunctionDeclaration) {
        val taken =
            (listOfNotNull(rule.extensionReceiver) + rule.contextParameters.map { it.type } + rule.parameters.map { it.type })
                .map { it.resolve().expanded() }
                .flatMap { type -> listOf(type) + type.arguments.mapNotNull { it.type?.resolve() } }
                .mapNotNull { it.liveType() }
        for (type in taken + listOfNotNull(rule.returnedLive())) {
            val id = type.id?.takeIf { type.generic } ?: continue
            if (shapes.add(id)) writeShape(LiveRecord(type, rule.packageName.asString(), rule))
        }
    }

    /** Whether [type] with these [keys] can be a live value. Reports why not. */
    private fun accepts(
        type: KSClassDeclaration,
        keys: List<KSValueParameter>,
    ): Boolean {
        // A value is told changed by comparing it with the one before, which a write to either would falsify.
        val changing = type.getDeclaredProperties().filter { it.isMutable }.toList()
        // Only the engine knows what gives a value at a place in content, which is what a watched formula is.
        val stranger = keys.firstOrNull { !it.type.resolve().isIdentity() }?.takeUnless { type isType TypewriterApi.Watched }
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
        record.keys.forEach { function.addParameter(it.name, it.type.bounded()) }
        function.addStatement("return %L", record.keyOf { CodeBlock.of("%N", it.name) })
        val file = GeneratedFile.builder(record.packageName, record.keyFunction.simpleName).addFunction(function.build())
        // An engine finds the values of a view by identity, so a key that names content has no expression.
        if (record.keys.all { it.type.isIdentity() }) {
            file.addFunction(record.watchedOne()).addFunction(record.watchedAll())
        }
        output.write(file.build(), record.origin)
    }

    private fun writeShape(record: LiveRecord) {
        val shape = ClassName(record.packageName, record.type.baseName + "LiveShape")

        fun property(
            name: String,
            type: TypeName,
            value: CodeBlock,
        ) = PropertySpec.builder(name, type, KModifier.OVERRIDE).initializer(value).build()
        val inputs =
            record.keys
                .map { CodeBlock.of("%T(%S, %M<%T>())", TypewriterApi.RuleInput, it.name, typeOf, it.type.bounded()) }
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
                        .addStatement("return %L", record.key { CodeBlock.of("value.%N", it.name) })
                        .build(),
                ).build()
        if (output.write(GeneratedFile.builder(shape.packageName, shape.simpleName).addType(body).build(), record.origin)) {
            engineParts.provideGenerated(shape, listOf(TypewriterApi.LiveShape, TypewriterApi.EnginePart), record.origin)
        }
    }

    context(resolver: Resolver)
    private fun writeReader(record: LiveRecord) {
        // One field is the value itself, several read as the record, and none says only that the value exists.
        val result =
            when (record.fields.size) {
                0 -> resolver.builtIns.booleanType
                1 -> record.fields.single().type
                else -> record.type.type
            }
        val read = record.keys.map { resolver.formulaType(it) } + result
        // Only a record of the catalog can be an item of a list a formula reads.
        val every = if (record.type.generic) null else resolver.listTypeOf(record.type.type)
        val slots = (read + listOfNotNull(every)).map { resolver.createKSTypeReferenceFromKSType(it) }
        val typeOwner = TypeDefinitionId.qualified("formula", "${record.packageName}.${record.type.baseName}.live")
        val conversion =
            KspTypeGraphConverter().convertSignature(record.type.declaration, typeOwner, slots) { problems ->
                problems.forEach { logger.error(it.toString(), record.origin) }
            } ?: return
        val signature = record.signature(conversion)
        val all = every?.let { FunctionTypeTemplate(context = emptyList(), parameters = emptyList(), result = conversion.positions.last()) }
        val referenced = conversion.positions.flatMapTo(linkedSetOf()) { it.referencedDefinitions() }
        val references = owners.references(conversion.declarations, referenced, record.type.declaration) ?: return
        val reader = ClassName(record.packageName, record.type.baseName + "GeneratedLiveReader")
        val function =
            CodeBlock
                .builder()
                .add("%M(%S, signature", TypewriterApi.liveReader, record.type.readerName)
                .apply {
                    if (all != null) {
                        add(", %M(%S, all) { fromKotlin(", TypewriterApi.liveReader, record.type.readerName)
                        add("liveAll<%T>(%S), all.result) }", record.name, record.id)
                    }
                }.add(") { arguments ->\n⇥%L\n⇤}", record.read())
                .build()
        val signatures = listOfNotNull("signature" to signature, all?.let { "all" to it })
        val body =
            TypeSpec
                .classBuilder(reader)
                .addSuperinterface(TypewriterApi.GeneratedFormulaProvider)
                .addProperties(
                    signatures.map { (name, template) ->
                        PropertySpec
                            .builder(name, FunctionTypeTemplate::class, KModifier.PRIVATE)
                            .initializer(context(references) { template.code() })
                            .build()
                    },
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
            record.origin,
        )
    }
}

/** What a formula gives for [key]. Naming an entry gives a reference to an `E`, where the key is a `ResourceIdentity<E>`. */
private fun Resolver.formulaType(key: LiveField): KSType {
    if (!key.namesContent()) return key.type
    val reference = checkNotNull(getClassDeclarationByName(TypewriterApi.Ref.canonicalName))
    val source = checkNotNull(getClassDeclarationByName(TypewriterApi.ContentReferencesSource.canonicalName)).asStarProjectedType()
    val endpoint = getTypeArgument(createKSTypeReferenceFromKSType(source), Variance.INVARIANT)
    return reference.asType(
        listOf(
            endpoint,
            key.type
                .expanded()
                .arguments
                .single(),
        ),
    )
}

private fun LiveField.namesContent(): Boolean =
    (type.expanded().declaration as? KSClassDeclaration)?.isType(TypewriterApi.ResourceIdentity) == true

private fun Resolver.listTypeOf(item: KSType): KSType {
    val list = checkNotNull(getClassDeclarationByName("kotlin.collections.List"))
    return list.asType(listOf(getTypeArgument(createKSTypeReferenceFromKSType(item), Variance.INVARIANT)))
}

/** One live type, where its generated parts go, and the declaration they are generated for. */
private class LiveRecord(
    val type: LiveType,
    val packageName: String,
    val origin: KSDeclaration,
) {
    val name: TypeName = type.type.bounded()
    val id: String = checkNotNull(type.id)
    val keys: List<LiveField> = type.keys
    val fields: List<LiveField> = type.fields

    /** The function that names a key, which only a type that is one record has. */
    val keyFunction = MemberName(packageName, type.baseName + "Key")

    /** What is generated for the record as a catalog type. */
    private val sdk = SdkNames.of(type.declaration)

    /** The keys scope fills, then the keys a call passes. */
    private val filled = keys.filterIndexed { index, key -> index == 0 || !key.namesContent() }
    private val passed = keys - filled.toSet()

    /** The key whose parts are what [part] gives. */
    fun key(part: (LiveField) -> CodeBlock): CodeBlock =
        if (type.generic) {
            keyOf(part)
        } else {
            CodeBlock.of("%M(%L)", keyFunction, keys.map { CodeBlock.of("%N = %L", it.name, part(it)) }.joinToCode())
        }

    fun keyOf(part: (LiveField) -> CodeBlock): CodeBlock =
        CodeBlock.of(
            "%T(%S, mapOf(%L))",
            TypewriterApi.LiveKey.parameterizedBy(name),
            id,
            keys.map { CodeBlock.of("%S to %L", it.name, part(it)) }.joinToCode(),
        )

    /** `XKey` with an expression for every key, for a presentation to watch one value. */
    fun watchedOne(): FunSpec =
        FunSpec
            .builder(keyFunction.simpleName)
            .addKdoc("The live [%T] of these keys, for a presentation to watch.", name)
            .returns(TypewriterApi.LiveValueKey.parameterizedBy(name, sdk.expressions))
            .apply { keys.forEach { addParameter(it.name, it.expression()) } }
            .addStatement(
                "return %T(%T.id, mapOf(%L), %T)",
                TypewriterApi.LiveValueKey,
                sdk.definition,
                keys.map { CodeBlock.of("%S to %N", it.name, it.name) }.joinToCode(),
                sdk.expressionsFactory,
            ).build()

    /** `XAll`, which takes the keys to select by, for a presentation to watch every value. */
    fun watchedAll(): FunSpec =
        FunSpec
            .builder(type.baseName + "All")
            .addKdoc("Every live [%T] that has the keys given here, for a presentation to watch.", name)
            .returns(TypewriterApi.LiveValuesKey.parameterizedBy(name, sdk.expressions))
            .apply {
                keys.forEach {
                    addParameter(ParameterSpec.builder(it.name, it.expression().copy(nullable = true)).defaultValue("null").build())
                }
            }.addStatement(
                "return %T(%T.id, listOfNotNull(%L).toMap(), %T)",
                TypewriterApi.LiveValuesKey,
                sdk.definition,
                keys.map { CodeBlock.of("%N?.let { %S to it }", it.name, it.name) }.joinToCode(),
                sdk.expressionsFactory,
            ).build()

    private fun LiveField.expression(): TypeName = TypewriterApi.Expr.parameterizedBy(type.bounded(), TypewriterApi.MissingPolicy)

    fun signature(conversion: KspSignatureConversion): FunctionTypeTemplate {
        fun slots(from: List<LiveField>) =
            from.map { FunctionParameterTemplate(name = type.formulaName(it), type = conversion.positions[keys.indexOf(it)]) }
        return FunctionTypeTemplate(context = slots(filled), parameters = slots(passed), result = conversion.positions[keys.size])
    }

    /** The reader's body: build the key from the call's arguments, read it, and give the value the result asks for. */
    fun read(): CodeBlock {
        val key =
            key { part ->
                val slot = if (part in filled) "context[${filled.indexOf(part)}]" else "parameters[${passed.indexOf(part)}]"
                val position = (filled + passed).indexOf(part)
                val given = CodeBlock.of("intoKotlin(arguments[%L], signature.%L.type)", position, slot)
                if (part.namesContent()) {
                    CodeBlock.of(
                        "%T((%L as %T).target)",
                        // It fits a key naming any entry, also where nothing says which.
                        TypewriterApi.ResourceIdentity.parameterizedBy(NOTHING),
                        given,
                        TypewriterApi.Ref.parameterizedBy(STAR, STAR),
                    )
                } else {
                    CodeBlock.of("%L as %T", given, part.type.bounded())
                }
            }
        val value =
            when (fields.size) {
                0 -> CodeBlock.of("%M(%L)", TypewriterApi.liveExists, key)
                1 -> CodeBlock.of("%M(%L).%N", TypewriterApi.livePresent, key, fields.single().name)
                else -> CodeBlock.of("%M(%L)", TypewriterApi.livePresent, key)
            }
        return CodeBlock.of("fromKotlin(%L, signature.result)", value)
    }
}

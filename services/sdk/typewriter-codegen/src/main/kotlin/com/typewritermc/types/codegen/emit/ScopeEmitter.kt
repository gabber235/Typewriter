package com.typewritermc.types.codegen.emit

import com.squareup.kotlinpoet.CodeBlock
import com.squareup.kotlinpoet.FileSpec
import com.squareup.kotlinpoet.FunSpec
import com.squareup.kotlinpoet.KModifier
import com.squareup.kotlinpoet.LIST
import com.squareup.kotlinpoet.LambdaTypeName
import com.squareup.kotlinpoet.MAP
import com.squareup.kotlinpoet.ParameterizedTypeName
import com.squareup.kotlinpoet.ParameterizedTypeName.Companion.parameterizedBy
import com.squareup.kotlinpoet.PropertySpec
import com.squareup.kotlinpoet.SET
import com.squareup.kotlinpoet.TypeName
import com.typewritermc.types.codegen.FieldShape
import com.typewritermc.types.codegen.SdkDeclaration
import com.typewritermc.types.codegen.SdkEmitter
import skirout.editor.v1.type_catalog.CollectionKind
import com.typewritermc.codegen.TypewriterApi as Api

/**
 * The accessors of a record type: record addresses and suspending value reads on `RecordScope<X>`, each reading through the entry
 * reader at the field's path below the scope. The read follows the field's shape to any depth: a `Var<T, C>` reads as
 * `T`, a record gives its own scope, a list, set or map holding either reads item by item in stored order, and an
 * optional one reads as null while nothing is stored. Anything else reads as stored. So `spoken.minLines()`,
 * `options()[0].text()` and a list of formulas all read as plain values.
 */
internal object ScopeEmitter : SdkEmitter {
    /** The scope every record's accessors are read on; a field named like one of its members never reaches its accessor. */
    val RECORD_SCOPES = listOf(Api.RecordScope)

    /** The scopes an entry is read through at its root, which add their own members to [RECORD_SCOPES]. */
    val ENTRY_SCOPES = RECORD_SCOPES + listOf(Api.Values, Api.Candidate, Api.Triggered)

    override fun FileSpec.Builder.emit(declaration: SdkDeclaration) {
        if (!declaration.record) return
        val receiver = Api.RecordScope.parameterizedBy(declaration.selfType)
        declaration.fields.forEach { field ->
            val path = CodeBlock.of("%M(%T.%N)", Api.pathOf, declaration.names.fields, field.property)
            val (type, read) = field.shape.read(path, depth = 0)
            val shape = field.shape
            if (shape is FieldShape.Record && !shape.isVar) {
                addProperty(
                    PropertySpec
                        .builder(field.property, type)
                        .addTypeVariables(declaration.typeVariables)
                        .receiver(receiver)
                        .getter(FunSpec.getterBuilder().addStatement("return %L", read).build())
                        .build(),
                )
            } else {
                addFunction(
                    FunSpec
                        .builder(field.property)
                        .addModifiers(KModifier.SUSPEND)
                        .addTypeVariables(declaration.typeVariables)
                        .receiver(receiver)
                        .returns(type)
                        .addStatement("return %L", read)
                        .build(),
                )
            }
        }
    }

    /** The type this shape reads as and the read of the value at [path]; [depth] names the item lambdas apart. */
    private fun FieldShape.read(
        path: CodeBlock,
        depth: Int,
    ): Pair<TypeName, CodeBlock> {
        val name = "item$depth"
        return when {
            this is FieldShape.Function -> {
                val parts = (native as ParameterizedTypeName).typeArguments
                val callable =
                    LambdaTypeName
                        .get(
                            parameters = parts.dropLast(1).toTypedArray(),
                            returnType = parts.last(),
                        ).copy(suspending = true)
                callable to CodeBlock.of("%M<%T>(%L)", Api.readAt, callable, path)
            }

            this is FieldShape.Record && isVar -> {
                val held = arguments.first()
                if (held is FieldShape.Function) return held.read(path, depth)
                val value = held.native
                value to CodeBlock.of("%M<%T>(%L)", Api.readAt, value, path)
            }

            this is FieldShape.Record -> {
                val record = native.copy(nullable = false)
                Api.RecordScope.parameterizedBy(record) to CodeBlock.of("%M<%T>(%L)", Api.recordAt, record, path)
            }

            this is FieldShape.Nullable && value.readsThrough -> {
                val (type, read) = value.read(path, depth)
                type.copy(nullable = true) to CodeBlock.of("if (%M(%L)) %L else null", Api.hasAt, path, read)
            }

            this is FieldShape.Sequence && item.readsThrough -> {
                val (type, read) = item.read(CodeBlock.of(name), depth + 1)
                val items = CodeBlock.of("%M(%L).map { %L -> %L }", Api.itemsAt, path, name, read)
                if (kind == CollectionKind.SET) {
                    SET.parameterizedBy(type) to CodeBlock.of("%L.toSet()", items)
                } else {
                    LIST.parameterizedBy(type) to items
                }
            }

            this is FieldShape.Mapping && value.readsThrough -> {
                val (type, read) = value.read(CodeBlock.of("%L.%M()", name, Api.mapValue), depth + 1)
                val keyRead = CodeBlock.of("%M<%T>(%L.%M())", Api.readAt, key.native, name, Api.mapKey)
                MAP.parameterizedBy(key.native, type) to
                    CodeBlock.of("%M(%L).associate { %L -> %L to %L }", Api.itemsAt, path, name, keyRead, read)
            }

            else -> {
                native to CodeBlock.of("%M<%T>(%L)", Api.readAt, native, path)
            }
        }
    }

    private val FieldShape.Record.isVar: Boolean get() = names.source == Api.Var

    /** Whether reading this shape goes through the reader below its own path: it holds a `Var` or a record somewhere. */
    private val FieldShape.readsThrough: Boolean
        get() =
            when (this) {
                is FieldShape.Record, is FieldShape.Function -> true
                is FieldShape.Nullable -> value.readsThrough
                is FieldShape.Sequence -> item.readsThrough
                is FieldShape.Mapping -> value.readsThrough
                else -> false
            }
}

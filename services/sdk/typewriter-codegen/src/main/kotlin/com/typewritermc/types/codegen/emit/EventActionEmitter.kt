package com.typewritermc.types.codegen.emit

import com.squareup.kotlinpoet.CodeBlock
import com.squareup.kotlinpoet.FileSpec
import com.squareup.kotlinpoet.FunSpec
import com.squareup.kotlinpoet.ParameterizedTypeName.Companion.parameterizedBy
import com.squareup.kotlinpoet.TypeSpec
import com.squareup.kotlinpoet.joinToCode
import com.typewritermc.events.codegen.isEvent
import com.typewritermc.types.codegen.SdkDeclaration
import com.typewritermc.types.codegen.SdkEmitter
import com.typewritermc.codegen.TypewriterApi as Api

/** Whether this is an event with one catalog type a presentation can name, which an abstract or a generic one has not. */
internal val SdkDeclaration.isSingleEvent: Boolean get() = source.isEvent() && !abstract && !generic

/** `XAction` of a concrete event `X`: one required expression per field, for a presentation to emit. */
internal object EventActionEmitter : SdkEmitter {
    override fun FileSpec.Builder.emit(declaration: SdkDeclaration) {
        if (!declaration.isSingleEvent) return
        val names = declaration.names
        val constructor =
            FunSpec
                .constructorBuilder()
                .apply {
                    declaration.fields.forEach { field ->
                        addParameter(field.property, Api.Expr.parameterizedBy(field.shape.native, Api.MissingPolicy))
                    }
                }.build()
        val fields = declaration.fields.map { field -> CodeBlock.of("%T(%S,♢%N)", Api.EventActionField, field.name, field.property) }
        addType(
            TypeSpec
                .classBuilder(names.action)
                .primaryConstructor(constructor)
                .superclass(Api.EventAction.parameterizedBy(names.source))
                .addSuperclassConstructorParameter("%T.id", names.definition)
                .addSuperclassConstructorParameter("listOf(%L)", fields.joinToCode())
                .build(),
        )
    }
}

package com.typewritermc.types.codegen.emit

import com.squareup.kotlinpoet.ClassName
import com.squareup.kotlinpoet.CodeBlock
import com.squareup.kotlinpoet.FileSpec
import com.squareup.kotlinpoet.FunSpec
import com.squareup.kotlinpoet.LambdaTypeName
import com.squareup.kotlinpoet.ParameterizedTypeName.Companion.parameterizedBy
import com.squareup.kotlinpoet.UNIT
import com.typewritermc.types.codegen.FieldShape
import com.typewritermc.types.codegen.SdkDeclaration
import com.typewritermc.types.codegen.SdkEmitter
import com.typewritermc.types.codegen.SdkField
import com.typewritermc.types.codegen.authoredType
import com.typewritermc.codegen.TypewriterApi as Api

/** Ordinary assignments share an invariant owner. Links and placement have their own operations. */
internal object WritesEmitter : SdkEmitter {
    override fun FileSpec.Builder.emit(declaration: SdkDeclaration) {
        if (!declaration.record || declaration.abstract || declaration.names.source in setOf(Api.Var, Api.Formula)) return
        declaration.fields.filter { it.link == null && !it.placement }.forEach { assignment(declaration, it) }
    }

    private fun FileSpec.Builder.assignment(
        declaration: SdkDeclaration,
        field: SdkField,
    ) {
        val shape = field.shape
        val selector = CodeBlock.of("%T.%N", declaration.names.fields, field.property)

        fun accessor(receiver: ClassName) =
            FunSpec
                .builder(field.property)
                .addTypeVariables(declaration.typeVariables)
                .receiver(receiver.parameterizedBy(declaration.selfType))
        addFunction(
            accessor(Api.Writes)
                .addParameter("input", shape.authoredType)
                .addStatement("assignGenerated(%L, %S, input)", selector, field.property)
                .build(),
        )
        if (shape !is FieldShape.Record) return
        if (shape.names.source == Api.Var) {
            val literal = shape.arguments.first()
            if ((literal as? FieldShape.Nullable)?.value is FieldShape.Parameter || literal is FieldShape.Parameter) return
            addFunction(
                accessor(Api.Writes)
                    .addParameter("literal", literal.authoredType)
                    .addStatement(
                        "assignGenerated(%L, %S, %T(literal))",
                        selector,
                        field.property,
                        Api.Var.nestedClass("Value").parameterizedBy(literal.authoredType, shape.arguments.last().native),
                    ).build(),
            )
        } else if (!shape.abstract && shape.names.source != Api.Formula) {
            addFunction(
                accessor(Api.Contributions)
                    .addParameter(
                        "block",
                        LambdaTypeName.get(receiver = Api.Contributions.parameterizedBy(shape.native), returnType = UNIT),
                    ).addStatement("openGenerated(%L, %T.id, block)", selector, shape.names.definition)
                    .build(),
            )
        }
    }
}

package com.typewritermc.types.codegen.emit

import com.google.devtools.ksp.symbol.ClassKind
import com.squareup.kotlinpoet.AnnotationSpec
import com.squareup.kotlinpoet.CodeBlock
import com.squareup.kotlinpoet.FileSpec
import com.squareup.kotlinpoet.FunSpec
import com.squareup.kotlinpoet.KModifier
import com.squareup.kotlinpoet.ParameterizedTypeName.Companion.parameterizedBy
import com.squareup.kotlinpoet.PropertySpec
import com.squareup.kotlinpoet.STAR
import com.squareup.kotlinpoet.TypeName
import com.squareup.kotlinpoet.TypeSpec
import com.squareup.kotlinpoet.asClassName
import com.typewritermc.codegen.kotlinCode
import com.typewritermc.configuration.field
import com.typewritermc.configuration.root
import com.typewritermc.discovery.GeneratedContract
import com.typewritermc.types.codegen.FieldShape
import com.typewritermc.types.codegen.SdkDeclaration
import com.typewritermc.types.codegen.SdkEmitter
import com.typewritermc.types.codegen.authoredType
import com.typewritermc.types.codegen.configurationScope
import com.typewritermc.types.codegen.configurationScopeCreation
import com.typewritermc.types.codegen.constant
import com.typewritermc.types.codegen.expressionFactory
import com.typewritermc.types.codegen.kotlinCode
import com.typewritermc.types.codegen.parameterizedOrSelf
import com.typewritermc.types.codegen.rawClass
import com.typewritermc.types.codegen.representationKind
import com.typewritermc.types.template
import skirout.editor.v1.catalog.RepresentationKind
import skirout.editor.v1.type_catalog.FieldPatternSegment
import skirout.editor.v1.type_catalog.RelativeFieldPattern
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.TypeTemplate
import kotlin.reflect.KClass
import com.typewritermc.codegen.TypewriterApi as Api

/** The concrete receiver for rules on this type and its fields. */
internal object RulesEmitter : SdkEmitter {
    override fun FileSpec.Builder.emit(declaration: SdkDeclaration) {
        val names = declaration.names
        val variables = declaration.typeVariables
        val root = declaration.rootConfiguration()
        addType(
            TypeSpec
                .classBuilder(names.configurationScope)
                .addTypeVariables(variables)
                .primaryConstructor(FunSpec.constructorBuilder().addParameter("collection", Api.ConfigurationCollectionScope).build())
                .addProperty(
                    PropertySpec
                        .builder(
                            "collection",
                            Api.ConfigurationCollectionScope,
                            KModifier.PRIVATE,
                        ).initializer("collection")
                        .build(),
                )
                // A following where clause on the same line parses as an infix call on the delegate.
                .addSuperinterface(root.scope, CodeBlock.of("%L\n", context(declaration.references) { root.delegate() }))
                .addFunctions(
                    declaration.fields.map { field ->
                        val pattern = RelativeFieldPattern(segments = listOf(FieldPatternSegment.field(field.name)))
                        val variable = (field.shape as? FieldShape.Record)?.takeIf { it.names.source == Api.Var }
                        val literal = variable?.arguments?.first()?.authoredType ?: field.shape.authoredType
                        val wrap =
                            if (variable == null) {
                                CodeBlock.of("it")
                            } else {
                                CodeBlock.of("%T.Value<%T, %T>(it)", Api.Var, literal, variable.arguments.last().native)
                            }
                        FunSpec
                            .builder(field.property)
                            .addParameter("configure", Api.FieldRules.parameterizedBy(literal, field.shape.configurationScope))
                            .addStatement(
                                "configure(collection.source<%T>(%S, %L) { %L }, %L)",
                                literal,
                                field.name,
                                context(declaration.references) { field.template.kotlinCode() },
                                wrap,
                                context(declaration.references) { field.shape.configurationScopeCreation("collection", pattern) },
                            ).build()
                    },
                ).build(),
        )
    }
}

/** The configuration of a declaration's own value, which its scope implementation delegates to. */
private class RootConfiguration(
    val scope: TypeName,
    val kind: RepresentationKind,
    val expected: TypeTemplate,
    val expressions: com.squareup.kotlinpoet.ClassName,
) {
    context(_: com.typewritermc.codegen.DefinitionReferences)
    fun delegate(): CodeBlock =
        CodeBlock.of(
            "collection.field(\n⇥%L,\n%T.%L,\n%L,\n%T::class as %T,\nemptyMap(),\n%T,\n⇤)",
            RelativeFieldPattern.root.kotlinCode(),
            RepresentationKind::class,
            kind.constant,
            expected.kotlinCode(),
            scope.rawClass,
            KClass::class.asClassName().parameterizedBy(scope),
            expressions,
        )
}

private fun SdkDeclaration.rootConfiguration(): RootConfiguration =
    when (val representation = definition.representation) {
        is RepresentationTemplate.ScalarWrapper -> {
            val shape =
                when (val own = shape) {
                    is FieldShape.Color, is FieldShape.Wrapped -> own
                    else -> FieldShape.Scalar(representation.value.kind, representation.value.kind.template, selfType)
                }
            RootConfiguration(
                scope = shape.configurationScope,
                kind = representation.value.kind.representationKind,
                expected = representation.value.kind.template,
                expressions = shape.expressionFactory,
            )
        }

        else -> {
            if (source.classKind == ClassKind.ENUM_CLASS) {
                RootConfiguration(
                    scope = Api.EnumField.parameterizedBy(starType),
                    kind = RepresentationKind.ENUMERATION,
                    expected = template.template,
                    expressions = Api.EnumExpressions.factory(),
                )
            } else {
                RootConfiguration(
                    scope = Api.RecordField.parameterizedBy(starType, names.expressions.parameterizedOrSelf(typeVariables.map { STAR })),
                    kind = RepresentationKind.RECORD,
                    expected = template.template,
                    expressions = names.expressionsFactory,
                )
            }
        }
    }

private fun com.squareup.kotlinpoet.ClassName.factory() = peerClass(simpleName + "Factory")

/** `@GeneratedContract(kind, Target::class)`, which marks a generated interface for provider adapter discovery. */
internal fun generatedContract(
    kind: GeneratedContract.Kind,
    declaration: SdkDeclaration,
): AnnotationSpec =
    AnnotationSpec
        .builder(GeneratedContract::class)
        .addMember("kind = %T.%L", GeneratedContract.Kind::class, kind.name)
        .addMember("target = %T::class", declaration.names.source)
        .build()

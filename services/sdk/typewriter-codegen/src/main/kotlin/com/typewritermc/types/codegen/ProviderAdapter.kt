package com.typewritermc.types.codegen

import com.google.devtools.ksp.symbol.KSClassDeclaration
import com.squareup.kotlinpoet.ClassName
import com.squareup.kotlinpoet.CodeBlock
import com.squareup.kotlinpoet.FileSpec
import com.squareup.kotlinpoet.FunSpec
import com.squareup.kotlinpoet.KModifier
import com.squareup.kotlinpoet.ParameterizedTypeName.Companion.parameterizedBy
import com.squareup.kotlinpoet.PropertySpec
import com.squareup.kotlinpoet.TypeName
import com.squareup.kotlinpoet.TypeSpec
import com.squareup.kotlinpoet.asClassName
import com.squareup.kotlinpoet.joinToCode
import com.squareup.kotlinpoet.ksp.toClassName
import com.typewritermc.codegen.DefinitionReferences
import com.typewritermc.codegen.GeneratedFile
import com.typewritermc.codegen.kotlinCode
import com.typewritermc.codegen.namedArguments
import com.typewritermc.codegen.sentenceCase
import com.typewritermc.discovery.GeneratedContract
import com.typewritermc.types.Resource
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.TypeDefinitionId
import com.typewritermc.codegen.TypewriterApi as Api

/**
 * The generated provider of one authored object for one generated contract.
 *
 * The provider is where the owner's concrete type arguments for operations meet the
 * generic loader, so there is one per authored object and contract, as for capabilities and registrars.
 */
internal class ProviderAdapter(
    owner: KSClassDeclaration,
    target: KSClassDeclaration,
    kind: GeneratedContract.Kind,
) {
    private val ownerClass = owner.toClassName()
    private val targetNames = SdkNames.of(target)
    private val targetParameters = target.typeParameters.size

    /** Unique per package: owner nested name, target and contract kind. */
    val name: ClassName =
        ClassName(ownerClass.packageName, "${ownerClass.simpleNames.joinToString("")}_${targetNames.baseName}${kind.suffix}Provider")

    fun check(): FileSpec =
        file(
            TypeSpec
                .classBuilder(name)
                .addSuperinterface(Api.GeneratedCheckProvider)
                .addProperty(targetProperty())
                .addFunction(
                    FunSpec
                        .builder("register")
                        .addModifiers(KModifier.OVERRIDE)
                        .receiver(Api.RealmChecks)
                        .addStatement("with(%T) { this@register.register() }", ownerClass)
                        .build(),
                ),
        )

    /**
     * The provider of one operation object. [application] is the closed resource application an `XOperation` contract
     * targets, with [arguments] its native then draft type arguments, or null for the root `ResourceOperation`, which
     * applies to any resource. [input] is the operation's native input type and [inputUse] its portable type, or null
     * for [Unit]. The default label is the object name in sentence case.
     */
    context(_: DefinitionReferences)
    fun operation(
        application: NamedTypeUse?,
        arguments: List<TypeName>,
        projections: List<CodeBlock>,
        input: TypeName,
        inputUse: NamedTypeUse?,
    ): FileSpec {
        val draft: TypeName
        val target: CodeBlock
        val subjects: CodeBlock
        val spec: TypeName
        if (application == null) {
            draft = Api.ResourceDraft
            target = CodeBlock.of("%T.ANY_RESOURCE", ResourceMatch::class)
            subjects = CodeBlock.of("%T", Api.AnyResourceSubjects)
            spec = Api.ResourceOperationSpecImpl.parameterizedBy(input)
        } else {
            draft = if (targetParameters == 0) targetNames.draft else targetNames.exactDraft.parameterizedBy(arguments)
            target = CodeBlock.of("%T(%L)", ResourceMatch.TypeWrapper::class, application.kotlinCode())
            val projection =
                if (targetParameters == 0) {
                    CodeBlock.of("%T", targetNames.draftProjection)
                } else {
                    CodeBlock.of(
                        "%M(%L,♢%T(%L)::bind)",
                        Api.draftViewProjection,
                        application.kotlinCode(),
                        targetNames.exactDraftType.parameterizedOrSelf(arguments),
                        projections.joinToCode(",♢"),
                    )
                }
            subjects = CodeBlock.of("%M(%L)", Api.projectedSubjects, projection)
            spec = targetNames.operationSpecImpl.parameterizedOrSelf(arguments + input)
        }
        val inputCode =
            if (inputUse ==
                null
            ) {
                CodeBlock.of("%T", Api.OperationInputNone)
            } else {
                CodeBlock.of("%T(%L)", Api.OperationInputTyped, inputUse.kotlinCode())
            }
        return file(
            TypeSpec
                .classBuilder(name)
                .addSuperinterface(Api.GeneratedResourceOperationProvider)
                .addFunction(
                    FunSpec
                        .builder("contribute")
                        .addModifiers(KModifier.OVERRIDE)
                        .addParameter("origin", Api.ProviderOrigin)
                        .returns(Api.OperationDeclaration)
                        .addCode(
                            "return %M<%T,♢%T>%L { spec ->\n⇥with(%T) { %T(spec).declare() }\n⇤}\n",
                            Api.collectOperation,
                            draft,
                            input,
                            namedArguments(
                                "origin" to CodeBlock.of("origin"),
                                "declaration" to CodeBlock.of("%S", ownerClass.canonicalName),
                                "target" to target,
                                "subjects" to subjects,
                                "input" to inputCode,
                                "defaultLabel" to CodeBlock.of("%S", ownerClass.simpleName.sentenceCase()),
                            ),
                            ownerClass,
                            spec,
                        ).build(),
                ),
        )
    }

    /**
     * The display provider of an owner implementing `XDisplay` of a resource type without type parameters, or the
     * root `ResourceDisplay` when the target is the unpublished `Resource` marker, which applies to any resource.
     */
    fun display(): FileSpec {
        val anyResource = targetNames.source == Resource::class.asClassName()
        val target =
            if (anyResource) {
                CodeBlock.of("%T.ANY_RESOURCE", ResourceMatch::class)
            } else {
                CodeBlock.of("%T(%T.id)", ResourceMatch.DefinitionWrapper::class, targetNames.definition)
            }
        val scope =
            if (anyResource) {
                CodeBlock.of("%T", Api.ResourceDisplaySubject)
            } else {
                CodeBlock.of("%T()", targetNames.displayScopeImpl)
            }
        return file(
            TypeSpec
                .classBuilder(name)
                .addSuperinterface(Api.GeneratedResourceDisplayProvider)
                .addProperty(
                    PropertySpec
                        .builder("target", ResourceMatch::class, KModifier.OVERRIDE)
                        .getter(FunSpec.getterBuilder().addStatement("return %L", target).build())
                        .build(),
                ).addFunction(
                    FunSpec
                        .builder("formulas")
                        .addModifiers(KModifier.OVERRIDE)
                        .returns(Api.DisplayFormulas)
                        .addCode(
                            """
                            |return with(%T) {
                            |    val scope = %L
                            |    %T(label = scope.label(),♢accent = scope.accent(),♢icon = scope.icon())
                            |}
                            |
                            """.trimMargin(),
                            ownerClass,
                            scope,
                            Api.DisplayFormulas,
                        ).build(),
                ),
        )
    }

    private fun targetProperty(): PropertySpec =
        PropertySpec
            .builder("target", TypeDefinitionId::class, KModifier.OVERRIDE)
            .initializer("%T.id", targetNames.definition)
            .build()

    private fun file(type: TypeSpec.Builder): FileSpec =
        GeneratedFile.builder(name.packageName, name.simpleName).addType(type.build()).build()
}

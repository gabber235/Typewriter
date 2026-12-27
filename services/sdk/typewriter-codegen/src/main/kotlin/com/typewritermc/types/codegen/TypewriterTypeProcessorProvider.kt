package com.typewritermc.types.codegen

import com.google.devtools.ksp.KSApiFeatures
import com.google.devtools.ksp.getAllSuperTypes
import com.google.devtools.ksp.getClassDeclarationByName
import com.google.devtools.ksp.processing.CodeGenerator
import com.google.devtools.ksp.processing.KSPLogger
import com.google.devtools.ksp.processing.Resolver
import com.google.devtools.ksp.processing.SymbolProcessor
import com.google.devtools.ksp.processing.SymbolProcessorEnvironment
import com.google.devtools.ksp.processing.SymbolProcessorProvider
import com.google.devtools.ksp.symbol.ClassKind
import com.google.devtools.ksp.symbol.KSAnnotated
import com.google.devtools.ksp.symbol.KSClassDeclaration
import com.google.devtools.ksp.symbol.KSType
import com.google.devtools.ksp.symbol.KSTypeAlias
import com.google.devtools.ksp.symbol.KSTypeParameter
import com.google.devtools.ksp.symbol.Modifier
import com.google.devtools.ksp.symbol.Origin
import com.google.devtools.ksp.symbol.Variance
import com.google.devtools.ksp.validate
import com.squareup.kotlinpoet.ANY
import com.squareup.kotlinpoet.ClassName
import com.squareup.kotlinpoet.FileSpec
import com.squareup.kotlinpoet.TypeName
import com.squareup.kotlinpoet.TypeVariableName
import com.squareup.kotlinpoet.asClassName
import com.squareup.kotlinpoet.ksp.TypeParameterResolver
import com.squareup.kotlinpoet.ksp.toClassName
import com.squareup.kotlinpoet.ksp.toTypeName
import com.squareup.kotlinpoet.ksp.toTypeParameterResolver
import com.typewritermc.capability.codegen.CapabilityProviderProcessor
import com.typewritermc.codegen.DefinitionReferences
import com.typewritermc.codegen.GeneratedFile
import com.typewritermc.codegen.GeneratedOutput
import com.typewritermc.codegen.KnownTypes
import com.typewritermc.codegen.TypeParameterBindings
import com.typewritermc.codegen.TypewriterApi
import com.typewritermc.codegen.annotation
import com.typewritermc.codegen.argument
import com.typewritermc.codegen.boundToAny
import com.typewritermc.codegen.classes
import com.typewritermc.codegen.compiledBounds
import com.typewritermc.codegen.enumArgumentOrNull
import com.typewritermc.codegen.getSymbolsWithAnnotation
import com.typewritermc.codegen.implements
import com.typewritermc.codegen.isOneOf
import com.typewritermc.codegen.isType
import com.typewritermc.codegen.portableScalarKind
import com.typewritermc.codegen.rawAnnotation
import com.typewritermc.codegen.referencedIds
import com.typewritermc.codegen.sentenceCase
import com.typewritermc.configuration.field
import com.typewritermc.discovery.GeneratedContract
import com.typewritermc.discovery.GeneratedProviderIndex
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.discovery.codegen.RegistrarProviderProcessor
import com.typewritermc.events.codegen.EnginePartProviderProcessor
import com.typewritermc.events.codegen.EventShapeEmitter
import com.typewritermc.events.codegen.HandlerPlanProcessor
import com.typewritermc.formula.codegen.DynamicProviderProcessor
import com.typewritermc.formula.codegen.FormulaProviderProcessor
import com.typewritermc.formula.codegen.ProducedOutputsProcessor
import com.typewritermc.live.codegen.LiveProcessor
import com.typewritermc.presentation.codegen.CollectionProjectionProviderProcessor
import com.typewritermc.stored.codegen.StoredProcessor
import com.typewritermc.types.Color
import com.typewritermc.types.DeletionPolicy
import com.typewritermc.types.EndpointSlot
import com.typewritermc.types.Icon
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.RelationDeletePolicy
import com.typewritermc.types.Resource
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.TypeDisplay
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterGeneratedEndpoint
import com.typewritermc.types.TypewriterRelationFamily
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.TypewriterTypeImports
import com.typewritermc.types.catalog.referencedDefinitions
import com.typewritermc.types.codegen.emit.BindEmitter
import com.typewritermc.types.codegen.emit.CheckEmitter
import com.typewritermc.types.codegen.emit.DefinitionEmitter
import com.typewritermc.types.codegen.emit.DisplayEmitter
import com.typewritermc.types.codegen.emit.DraftEmitter
import com.typewritermc.types.codegen.emit.EventActionEmitter
import com.typewritermc.types.codegen.emit.ExpressionsEmitter
import com.typewritermc.types.codegen.emit.FieldsEmitter
import com.typewritermc.types.codegen.emit.NativeBindingEmitter
import com.typewritermc.types.codegen.emit.OperationEmitter
import com.typewritermc.types.codegen.emit.PresentationEmitter
import com.typewritermc.types.codegen.emit.RulesEmitter
import com.typewritermc.types.codegen.emit.ScopeEmitter
import com.typewritermc.types.codegen.emit.SdkEndpoint
import com.typewritermc.types.codegen.emit.SdkRelation
import com.typewritermc.types.codegen.emit.SetupEmitter
import com.typewritermc.types.codegen.emit.WritesEmitter
import com.typewritermc.types.codegen.emit.endpointBindingsFile
import com.typewritermc.types.codegen.emit.file
import com.typewritermc.types.codegen.emit.hasNativeBinding
import com.typewritermc.types.ksp.EndpointUsageValidator
import com.typewritermc.types.ksp.KspTypeConversionResult
import com.typewritermc.types.ksp.KspTypeGraphConverter
import com.typewritermc.types.ksp.OwnedFieldDeclaration
import com.typewritermc.types.ksp.RELATION_LINK_TARGET_BOUND
import com.typewritermc.types.ksp.StarShape
import com.typewritermc.types.ksp.starShape
import com.typewritermc.types.ksp.typeDefinitionIdentity
import com.typewritermc.types.mapTemplate
import com.typewritermc.types.memberOwner
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.nullable
import com.typewritermc.types.substitute
import com.typewritermc.types.template
import com.typewritermc.types.toTemplate
import com.typewritermc.types.unknownVariant
import com.typewritermc.types.use
import skirout.editor.v1.catalog.EndpointBindingTemplate
import skirout.editor.v1.catalog.EndpointCardinality
import skirout.editor.v1.type_catalog.FieldPatternSegment
import skirout.editor.v1.type_catalog.NamedTypeTemplate
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.RelativeFieldPattern
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ResourceMatchTemplate
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeParameter
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse

class TypewriterTypeProcessorProvider : SymbolProcessorProvider {
    override fun create(environment: SymbolProcessorEnvironment): SymbolProcessor =
        TypewriterTypeProcessor(environment.codeGenerator, environment.logger, environment.options)
}

/** Emission order is the order of declarations in each generated SDK file. */
internal val SDK_EMITTERS: List<SdkEmitter> =
    listOf(
        FieldsEmitter,
        WritesEmitter,
        ScopeEmitter,
        BindEmitter,
        ExpressionsEmitter,
        EventActionEmitter,
        RulesEmitter,
        OperationEmitter,
        PresentationEmitter,
        DisplayEmitter,
        CheckEmitter,
        DraftEmitter,
        SetupEmitter,
        DefinitionEmitter,
        NativeBindingEmitter,
    )

/**
 * Collects contributions across KSP rounds and publishes one provider index when processing finishes.
 * Unresolved source graphs are deferred so contracts generated in earlier rounds can become inputs.
 * Emission sets belong to this compilation and prevent duplicate files across those rounds.
 *
 * Source declarations own their SDK output. Dependency declarations are claimed only when explicitly
 * imported or when the artifact opts into claiming its dependency closure. Generated adapters retain
 * authored callbacks; catalog assembly and runtime binding remain the consumers' responsibility.
 */
private class TypewriterTypeProcessor(
    codeGenerator: CodeGenerator,
    private val logger: KSPLogger,
    private val options: Map<String, String>,
) : SymbolProcessor {
    override val apiFeatures = KSApiFeatures(enableBackingFields = false, enableContextParameters = true)

    private val output =
        GeneratedOutput(codeGenerator, logger, options[SOURCE_PART_OPTION].orEmpty(), options[ARTIFACT_OPTION].orEmpty())
    private val owners = DefinitionOwners(logger, ::isEmittedHere)
    private val generatedTypes = mutableSetOf<String>()
    private val processedTypeRoots = mutableSetOf<String>()
    private val generatedRelations = mutableSetOf<String>()
    private val generatedEndpointBindingRoots = mutableSetOf<String>()
    private val explicitlyImportedTypes = mutableSetOf<String>()
    private val authoring = AuthoringProcessor(output, logger)
    private val registrarProviders = RegistrarProviderProcessor(output, logger)
    private val collectionProjectionProviders = CollectionProjectionProviderProcessor(output, logger)
    private val capabilityProviders = CapabilityProviderProcessor(output, owners, logger, options[SOURCE_PART_OPTION].orEmpty())
    private val formulaProviders =
        FormulaProviderProcessor(output, owners, logger) { type ->
            type.qualifiedName?.asString().let { it in explicitlyImportedTypes || it in generatedTypes }
        }
    private val dynamicProviders = DynamicProviderProcessor(output, logger)
    private val producedOutputs = ProducedOutputsProcessor(output, logger, apiFeatures)
    private val engineParts = EnginePartProviderProcessor(output, logger)
    private val stored = StoredProcessor(output, logger, apiFeatures, engineParts)
    private val live = LiveProcessor(output, owners, logger, engineParts, options[SOURCE_PART_OPTION].orEmpty())
    private val handlerPlans = HandlerPlanProcessor(output, engineParts, live, logger, apiFeatures)
    private val eventShapes = EventShapeEmitter(output, engineParts, logger)
    private val claimDependencyClosure = options[CLAIM_DEPENDENCY_CLOSURE_OPTION]?.toBooleanStrictOrNull() == true
    private var optionsValidated = false

    override fun process(resolver: Resolver): List<KSAnnotated> {
        if (!optionsValidated) {
            optionsValidated = true
            if (!validateOptions()) return emptyList()
        }
        return context(resolver) { processRound() }
    }

    context(resolver: Resolver)
    private fun processRound(): List<KSAnnotated> {
        val deferred = mutableListOf<KSAnnotated>()
        deferred += registrarProviders.process(resolver)
        deferred += collectionProjectionProviders.process(resolver)
        deferred += capabilityProviders.process(resolver)
        resolver
            .getSymbolsWithAnnotation(TypewriterTypeImports::class)
            .filterIsInstance<KSClassDeclaration>()
            .forEach { carrier ->
                if (!carrier.validate(apiFeatures = apiFeatures)) {
                    deferred += carrier
                    return@forEach
                }
                val imported = carrier.rawAnnotation(TypewriterTypeImports::class)?.argument("types") as? List<*> ?: emptyList<Any>()
                imported
                    .filterIsInstance<KSType>()
                    .mapNotNull { type -> type.declaration as? KSClassDeclaration }
                    .forEach { declaration ->
                        declaration.qualifiedName?.asString()?.let(explicitlyImportedTypes::add)
                        if (declaration.isTypeGraphReady()) generateType(declaration) else deferred += carrier
                    }
            }
        resolver
            .getSymbolsWithAnnotation(ReferenceContract::class)
            .filterIsInstance<KSClassDeclaration>()
            .forEach { relation -> if (relation.validate(apiFeatures = apiFeatures)) generateRelation(relation) else deferred += relation }
        val directlyAnnotated = resolver.getSymbolsWithAnnotation(TypewriterType::class).filterIsInstance<KSClassDeclaration>().toList()
        val nestedAnnotated =
            directlyAnnotated
                .asSequence()
                .flatMap { declaration -> classes(declaration.declarations) + declaration.getSealedSubclasses() }
                .filter { declaration -> declaration.rawAnnotation(TypewriterType::class) != null }
        val declarations =
            (directlyAnnotated.asSequence() + nestedAnnotated)
                .distinctBy { it.qualifiedName?.asString() }
                .toList()
        declarations.filterNot { it.isTypeGraphReady() }.forEach(deferred::add)
        declarations
            .filter { it.isTypeGraphReady() }
            .sortedBy { it.qualifiedName?.asString() }
            .forEach { generateType(it) }
        resolver.getAllFiles().forEach { file ->
            authoring.checkUnowned(file.declarations)
            classes(file.declarations).forEach { declaration ->
                val unresolved = declaration.superTypes.any { it.resolve().isError }
                if (unresolved) {
                    if (declaration.origin.name == "KOTLIN") deferred += declaration
                    return@forEach
                }
                authoring.process(declaration, deferred)
                if (declaration.classKind == ClassKind.OBJECT) generateAdapters(declaration)
            }
        }
        deferred += formulaProviders.process(resolver)
        deferred += dynamicProviders.process(resolver)
        deferred += producedOutputs.process(resolver)
        deferred += stored.process(resolver)
        deferred += handlerPlans.process(resolver)
        resolver
            .getAllFiles()
            .flatMap { it.declarations }
            .filterIsInstance<KSTypeAlias>()
            .forEach { live.alias(it) }
        // Events and engine parts are found by supertype: every class of this compilation's own sources.
        resolver
            .getAllFiles()
            .flatMap { classes(it.declarations) }
            .filter { it.origin == Origin.KOTLIN }
            .forEach { declaration ->
                eventShapes.emit(declaration)
                stored.record(declaration)
                // Its keys may name content whose references another round generates; the type above is deferred for the same reason.
                if (declaration.implements(TypewriterApi.Live) && declaration.isTypeGraphReady()) live.record(declaration)
                engineParts.provide(declaration)
            }
        return deferred.distinct()
    }

    override fun finish() {
        handlerPlans.finish()
        output.finish()
    }

    /** Whether this compilation emits the SDK of [declaration]: its own sources and the dependencies it claims. */
    private fun isEmittedHere(declaration: KSClassDeclaration): Boolean =
        declaration.origin.name == "KOTLIN" ||
            claimDependencyClosure ||
            declaration.qualifiedName?.asString() in explicitlyImportedTypes

    context(resolver: Resolver)
    private fun generateRelation(declaration: KSClassDeclaration) {
        val qualified = declaration.qualifiedName?.asString() ?: return
        if (!generatedRelations.add(qualified)) return
        val id = declaration.annotation<ReferenceContract>()?.id
        if (id.isNullOrBlank()) {
            logger.error("Reference contracts require a stable id.", declaration)
            return
        }
        val name = ClassName(declaration.packageName.asString(), declaration.simpleName.asString().removeSuffix("Contract"))
        val endpointDeclarations = linkedMapOf<TypeDefinitionId, KSClassDeclaration>()
        val sources =
            declaration.declarations
                .filterIsInstance<KSClassDeclaration>()
                .mapNotNull { endpoint -> endpoint.relationEndpoint(endpointDeclarations) }
                .toList()
        if (sources.size != 2) {
            logger.error("Reference contracts require exactly two One or Many endpoint declarations.", declaration)
            return
        }
        val families =
            (sequenceOf(declaration) + declaration.getAllSuperTypes().mapNotNull { it.declaration as? KSClassDeclaration })
                .mapNotNull { it.annotation<TypewriterRelationFamily>()?.id }
                .distinct()
                .sorted()
                .toList()
        val (first, second) = sources.mapIndexed { index, source -> source.copy(slot = EndpointSlot.entries[index]).toEndpoint() }
        // Each endpoint's link definition bounds its target by Resource, so the relation names Resource's definition.
        resolver.getClassDeclarationByName(checkNotNull(Resource::class.qualifiedName))?.let {
            endpointDeclarations[RELATION_LINK_TARGET_BOUND] =
                it
        }
        val referenced =
            first.resourceMatch.referencedDefinitions() + second.resourceMatch.referencedDefinitions() + RELATION_LINK_TARGET_BOUND
        val references = owners.references(endpointDeclarations, referenced, declaration) ?: return
        val relation = SdkRelation(name, id, first, second, families, references)
        output.provide(relation.file(), name, GeneratedProviderKind.Relation, declaration)
        relation.endpoints.forEach { endpoint -> output.index(relation.linkDefinitionClass(endpoint), GeneratedProviderKind.Type) }
    }

    /** The endpoint marker of a nested contract interface, or null after reporting why it is not an endpoint. */
    private fun KSClassDeclaration.relationEndpoint(
        declarations: MutableMap<TypeDefinitionId, KSClassDeclaration>,
    ): RelationEndpointSource? {
        val marker =
            superTypes.map { it.resolve() }.firstOrNull { type ->
                type.declaration isType One::class.asClassName() || type.declaration isType Many::class.asClassName()
            } ?: return null
        val resource =
            marker.arguments
                .singleOrNull()
                ?.type
                ?.resolve()
        val resourceDeclaration = resource?.declaration as? KSClassDeclaration
        if (resourceDeclaration == null ||
            !(resourceDeclaration isType Resource::class.asClassName() || resourceDeclaration.implements(Resource::class))
        ) {
            logger.error("Relation endpoints must name a registered resource declaration.", this)
            return null
        }
        val resourceMatch =
            when (val endpoint = resource.endpointMatch(resourceDeclaration, declarations)) {
                is EndpointMatch.Ready -> {
                    endpoint.match
                }

                is EndpointMatch.Rejected -> {
                    logger.error(endpoint.reason, this)
                    return null
                }
            }
        return RelationEndpointSource(
            name = simpleName.asString(),
            slot = EndpointSlot.First,
            resourceType = resource,
            resource = resourceMatch,
            cardinality = if (marker.declaration isType One::class.asClassName()) EndpointCardinality.ONE else EndpointCardinality.MANY,
            onDelete =
                rawAnnotation(DeletionPolicy::class)?.enumArgumentOrNull<RelationDeletePolicy>("onDelete") ?: RelationDeletePolicy.CLEAR,
        )
    }

    context(resolver: Resolver)
    private fun generateType(declaration: KSClassDeclaration) {
        val qualified = declaration.qualifiedName?.asString() ?: return
        if (!processedTypeRoots.add(qualified)) return
        if (Modifier.PRIVATE in declaration.modifiers) {
            logger.error("Typewriter types must be visible qualified declarations.", declaration)
            return
        }
        if (!declaration.hasValidTypeIdentity()) return
        val conversion = KspTypeGraphConverter().convertDeclaration(declaration)
        if (conversion is KspTypeConversionResult.Failure) {
            conversion.diagnostics.forEach { logger.error(it.toString(), it.symbol ?: declaration) }
            return
        }
        conversion as KspTypeConversionResult.Success
        if (declaration.implements(Resource::class)) {
            val diagnostics = EndpointUsageValidator().validate(declaration)
            diagnostics.forEach { diagnostic -> logger.error(diagnostic.message, diagnostic.symbol) }
            if (diagnostics.isNotEmpty()) return
        }
        val references = owners.references(conversion, declaration) ?: return
        val definitions = conversion.definitions.associateBy(TypeDefinition::id)
        conversion.declarations.forEach { (definition, sourceDeclaration) ->
            if (!isEmittedHere(sourceDeclaration)) return@forEach
            emitSdk(sourceDeclaration, definitions.getValue(definition), conversion, references)
        }
        if (claimDependencyClosure) {
            conversion.declarations.values
                .asSequence()
                .flatMap(KSClassDeclaration::getSealedSubclasses)
                .filter { subclass -> subclass.rawAnnotation(TypewriterType::class) != null }
                .forEach { generateType(it) }
        }
        // Record contracts such as Page declare bindings of their own that every implementation inherits.
        conversion.declarations.values
            .asSequence()
            .filter { resource -> resource == declaration || isEmittedHere(resource) }
            .filter { resource -> resource.implements(Resource::class) }
            .filter { resource -> resource.qualifiedName?.asString()?.let(generatedEndpointBindingRoots::add) == true }
            .forEach { resource -> emitEndpointBindings(resource, definitions, references) }
    }

    context(resolver: Resolver)
    private fun emitSdk(
        declaration: KSClassDeclaration,
        typeDefinition: TypeDefinition,
        conversion: KspTypeConversionResult.Success,
        references: DefinitionReferences,
    ) {
        val qualified = declaration.qualifiedName?.asString() ?: return
        if (!generatedTypes.add(qualified)) return
        val accessors = declaration.effectiveAccessorFields(typeDefinition, conversion) ?: return
        val display = declaration.validatedDisplay() ?: return
        val searchKey = declaration.validatedSearchKey() ?: return
        val parameters = declaration.typeParameters.toTypeParameterResolver()
        val model =
            context(parameters) {
                val typeVariables = declaration.typeVariables()
                SdkDeclaration(
                    source = declaration,
                    definition = typeDefinition,
                    names = SdkNames.of(declaration),
                    typeVariables = typeVariables,
                    fields =
                        accessors.map { accessor ->
                            SdkField(
                                name = accessor.field.name,
                                property = accessor.field.sourceName,
                                template = accessor.field.template,
                                shape = classify(accessor.field.template, accessor.type),
                                link = accessor.type.sdkLink(),
                                placement = accessor.type.isPlacement(),
                            )
                        },
                    ownedFields = conversion.ownedFields[typeDefinition.id].orEmpty(),
                    shape =
                        declaration.declarationShape(
                            template =
                                typeDefinition.id.namedTemplate(typeDefinition.parameters.map { it.key.template }).template,
                            native = SdkNames.of(declaration).source.parameterizedOrSelf(typeVariables),
                            arguments =
                                typeVariables.mapIndexed { index, variable ->
                                    FieldShape.Parameter(index, ParameterKey(owner = typeDefinition.id, index = index).template, variable)
                                },
                        ),
                    references = references,
                    display = display,
                    searchKey = searchKey.value,
                    cases = conversion.casesWithoutDeclaration(typeDefinition),
                )
            }
        if (model.record && !model.accessorsReachable()) return
        val file = GeneratedFile.builder(model.names.definition.packageName, model.names.file)
        SDK_EMITTERS.forEach { emitter -> with(emitter) { file.emit(model) } }
        if (!output.write(file.build(), declaration)) return
        output.index(model.names.definition, GeneratedProviderKind.Type)
        if (model.hasNativeBinding) output.index(model.names.nativeBindingFactory, GeneratedProviderKind.NativeBinding)
    }

    /**
     * Reports every field whose accessor a member of a generated scope would hide; true when there is none. Every record
     * is read on `RecordScope` and presented on its presentation scope, a `Layout`; an entry is also read at its root
     * through `Values`, `Candidate` and `Triggered`.
     */
    context(resolver: Resolver)
    private fun SdkDeclaration.accessorsReachable(): Boolean {
        val readScopes = if (source.implements(TypewriterApi.Entry)) ScopeEmitter.ENTRY_SCOPES else ScopeEmitter.RECORD_SCOPES
        val members = scopeMembers(readScopes + TypewriterApi.Layout)
        val hidden = fields.filter { it.property in members }
        val properties = source.getAllProperties().associateBy { it.simpleName.asString() }
        hidden.forEach { field ->
            logger.error(
                "A record field cannot be named `${field.property}`: `${members.getValue(field.property)}.${field.property}` " +
                    "hides its accessor; rename the field.",
                properties[field.property] ?: source,
            )
        }
        return hidden.isEmpty()
    }

    /**
     * Every property name of [scopes] with the first scope that declares it, read from their declarations so a new scope
     * member is covered at once. A scope missing from the classpath has no accessors to hide, so it adds no names.
     */
    context(resolver: Resolver)
    private fun scopeMembers(scopes: List<ClassName>): Map<String, String> =
        scopes
            .mapNotNull { scope -> resolver.getClassDeclarationByName(scope.canonicalName) }
            .flatMap { scope -> scope.getAllProperties().map { it.simpleName.asString() to scope.simpleName.asString() } }
            .distinctBy { it.first }
            .toMap()

    /** The case definitions of [owner] that no Kotlin declaration emits, such as the unit cases of an enum. */
    private fun KspTypeConversionResult.Success.casesWithoutDeclaration(owner: TypeDefinition): List<TypeDefinition> =
        definitions.filter { case -> case.id.memberOwner == owner.id && case.id !in declarations }

    /**
     * The declaration's type variables without their variance, as every emitted type uses them: their compiled bounds,
     * or `Any` alone for a parameter declared non null, so an emitted type applied to its own parameter stays in bounds.
     */
    context(parameters: TypeParameterResolver)
    private fun KSClassDeclaration.typeVariables(): List<TypeVariableName> =
        typeParameters.map { parameter ->
            TypeVariableName(
                parameter.name.asString(),
                parameter
                    .compiledBounds()
                    .map { it.toTypeName(parameters) }
                    .toList()
                    .ifEmpty { listOfNotNull(ANY.takeIf { parameter.boundToAny() }) },
            )
        }

    /**
     * The complete display of this declaration: `@TypewriterDisplay` parts where given, otherwise the class name in
     * sentence case and the framework default icon and color. Null after reporting an invalid color or icon.
     */
    private fun KSClassDeclaration.validatedDisplay(): TypeDisplay? {
        val display = annotation<TypewriterDisplay>()
        val icon =
            display?.icon?.takeIf(String::isNotBlank)?.let { value ->
                Icon.parse(value).takeIf { it is Icon.Iconify || value.isSvgMarkup() } ?: run {
                    logger.error("TypewriterDisplay icon must use Iconify prefix:name syntax or inline SVG markup, found $value.", this)
                    return null
                }
            }
        val color =
            display?.color?.takeIf(String::isNotEmpty)?.let { value ->
                runCatching { Color.parseRgb(value) }.getOrNull() ?: run {
                    logger.error("TypewriterDisplay color must use #RRGGBB syntax, found $value.", this)
                    return null
                }
            }
        return TypeDisplay(
            name = display?.name?.takeIf(String::isNotBlank) ?: simpleName.asString().sentenceCase(),
            description = display?.description.orEmpty(),
            icon = icon ?: TypeDisplay.DEFAULT_ICON,
            color = color ?: TypeDisplay.DEFAULT_COLOR,
        )
    }

    /**
     * The search scope keyword of a resource declaration, `@TypewriterDisplay(searchKey)` or the class name in lower
     * case; [Validated.value] is null for a type that is not a resource. Null after reporting an invalid key.
     */
    private fun KSClassDeclaration.validatedSearchKey(): Validated<String?>? {
        val declared = annotation<TypewriterDisplay>()?.searchKey.orEmpty()
        if (!implements(Resource::class)) {
            if (declared.isEmpty()) return Validated(null)
            logger.error("TypewriterDisplay searchKey requires a type that implements Resource.", this)
            return null
        }
        val key = declared.ifEmpty { simpleName.asString().lowercase() }
        if (!SEARCH_KEY.matches(key)) {
            logger.error(
                "TypewriterDisplay searchKey must be a lower case letter followed by lower case letters or digits, found $key.",
                this,
            )
            return null
        }
        if (key == RESERVED_SEARCH_KEY) {
            logger.error("TypewriterDisplay searchKey $key is reserved for the editor's type selector; declare another searchKey.", this)
            return null
        }
        return Validated(key)
    }

    private fun KSClassDeclaration.effectiveAccessorFields(
        root: TypeDefinition,
        conversion: KspTypeConversionResult.Success,
    ): List<EffectiveAccessorField>? {
        if (root.representation !is RepresentationTemplate.RecordWrapper || classKind == ClassKind.ENUM_CLASS) return emptyList()
        val definitions = conversion.definitions.associateBy(TypeDefinition::id)
        var valid = true

        fun collect(
            template: NamedTypeTemplate,
            stack: Set<TypeDefinitionId>,
        ): List<OwnedFieldDeclaration> {
            if (template.definition in stack) return emptyList()
            val definition = definitions.getValue(template.definition)
            val substitutions =
                definition.parameters
                    .map(TypeParameter::key)
                    .zip(template.arguments)
                    .toMap()
            val inherited =
                definition.parents.flatMap { parent ->
                    collect(parent.substitute(substitutions), stack + template.definition)
                }
            val own =
                conversion.ownedFields[definition.id].orEmpty().map { field ->
                    field.copy(template = field.template.substitute(substitutions))
                }
            val ownByName = own.associateBy(OwnedFieldDeclaration::name)
            val inheritedByName = inherited.groupBy(OwnedFieldDeclaration::name)
            for ((name, candidates) in inheritedByName) {
                if (name !in ownByName && candidates.distinctBy { it.owner to it.template }.size > 1) {
                    logger.error("Ambiguous inherited authoring field $name requires an explicit override.", this)
                    valid = false
                }
            }
            return (inherited.map(OwnedFieldDeclaration::name) + own.map(OwnedFieldDeclaration::name)).distinct().map { name ->
                ownByName[name] ?: inheritedByName.getValue(name).first()
            }
        }
        val fields = collect(root.id.namedTemplate(root.parameters.map { it.key.template }), emptySet())
        for ((name, candidates) in fields.groupBy(OwnedFieldDeclaration::sourceName)) {
            if (candidates.size > 1) {
                logger.error(
                    "Authoring property $name maps to conflicting serialized fields; preserve its inherited serialized name.",
                    this,
                )
                valid = false
            }
        }
        if (!valid) return null
        val properties = getAllProperties().associateBy { it.simpleName.asString() }
        // Unlike a star projection, the declaration type preserves its own generic parameters.
        val containing = asType(emptyList())
        return fields
            .mapNotNull { field ->
                val property = properties[field.sourceName]
                if (property == null) {
                    logger.error("No Kotlin property resolves inherited authoring field ${field.name}.", this)
                    valid = false
                    return@mapNotNull null
                }
                val resolved = property.asMemberOf(containing)
                if (resolved.isError) {
                    logger.error("Cannot resolve authoring field ${field.name} in ${simpleName.asString()}.", property)
                    valid = false
                    return@mapNotNull null
                }
                EffectiveAccessorField(field, resolved)
            }.takeIf { valid }
    }

    private fun emitEndpointBindings(
        declaration: KSClassDeclaration,
        definitions: Map<TypeDefinitionId, TypeDefinition>,
        references: DefinitionReferences,
    ) {
        val identity = declaration.typeDefinitionIdentity() ?: return
        val root = definitions[identity] ?: return
        val rootTemplate = root.id.namedTemplate(root.parameters.map { it.key.template })
        val bindings = discoverEndpointBindings(rootTemplate, definitions)
        if (bindings.isEmpty()) return
        val names = SdkNames.of(declaration)
        output.provide(
            context(references) { endpointBindingsFile(names, bindings) },
            names.endpointBindings,
            GeneratedProviderKind.EndpointBindings,
            declaration,
        )
    }

    /**
     * Emits a provider for every generated contract [owner] implements, found through `@GeneratedContract`.
     * Runs for every object in every round: a contract reached through a supertype generated in a later round only
     * becomes visible then, and [GeneratedOutput] skips providers already written.
     */
    context(resolver: Resolver)
    private fun generateAdapters(owner: KSClassDeclaration) {
        owner.getAllSuperTypes().forEach { contract ->
            val declaration = contract.declaration as? KSClassDeclaration ?: return@forEach
            val marker = declaration.rawAnnotation(GeneratedContract::class) ?: return@forEach
            val kind = marker.enumArgumentOrNull<GeneratedContract.Kind>("kind") ?: return@forEach
            val target = (marker.argument("target") as? KSType)?.declaration as? KSClassDeclaration ?: return@forEach
            val adapter = ProviderAdapter(owner, target, kind)
            val file =
                when (kind) {
                    GeneratedContract.Kind.Check -> {
                        adapter.check()
                    }

                    GeneratedContract.Kind.Operation -> {
                        operationAdapter(adapter, owner, contract, target)
                    }

                    GeneratedContract.Kind.Display -> {
                        displayAdapter(adapter, owner, target)
                    }
                } ?: return@forEach
            output.provide(file, adapter.name, kind.providerKind, owner)
        }
    }

    /**
     * The display provider of [owner], or null after reporting a display of a generic resource type. A display
     * publishes one target for every application of its type and editors pick it by type definition, so formulas
     * typed for one application would name the others; a display on a non generic contract the generic resource
     * implements names every application alike.
     */
    private fun displayAdapter(
        adapter: ProviderAdapter,
        owner: KSClassDeclaration,
        resource: KSClassDeclaration,
    ): FileSpec? {
        if (resource.typeParameters.isNotEmpty()) {
            logger.error(
                "Resource displays require a resource type without type parameters; declare the display on a non generic " +
                    "contract that ${resource.simpleName.asString()} implements.",
                owner,
            )
            return null
        }
        return adapter.display()
    }

    /** Validates an operation contract application and its input, and emits its provider, or reports why it cannot. */
    context(resolver: Resolver)
    private fun operationAdapter(
        adapter: ProviderAdapter,
        owner: KSClassDeclaration,
        contract: KSType,
        resource: KSClassDeclaration,
    ): FileSpec? {
        val input =
            operationInput(
                owner,
                contract.arguments
                    .lastOrNull()
                    ?.type
                    ?.resolve(),
            ) ?: return null
        if (resource.toClassName() == Resource::class.asClassName()) {
            val references = owners.references(input.declarations, input.referenced, owner) ?: return null
            return context(references) { adapter.operation(null, emptyList(), emptyList(), input.type, input.use) }
        }
        val count = resource.typeParameters.size
        val resourceArguments = contract.arguments.dropLast(1)
        val nativeArguments = resourceArguments.take(count)
        if (resourceArguments.size != count * 2 ||
            resourceArguments.any { argument ->
                val type = argument.type?.resolve()
                type == null || type.isError || type.declaration is KSTypeParameter
            }
        ) {
            logger.error("Resource operations require closed native and projection arguments without stars.", owner)
            return null
        }
        val applied = resource.asType(nativeArguments)
        val conversion = KspTypeGraphConverter().convert(applied)
        if (conversion !is KspTypeConversionResult.Success || conversion.root !is TypeUse.NamedWrapper) {
            logger.error("Resource operations require a supported closed resource application.", owner)
            return null
        }
        val application = conversion.root as TypeUse.NamedWrapper
        val nativeTypes = nativeArguments.map { requireNotNull(it.type).resolve() }
        val shapes =
            context(emptyList<KSTypeParameter>().toTypeParameterResolver()) {
                application.value.arguments.zip(nativeTypes) { use, type -> classify(use.toTemplate(), type) }
            }
        val expected = shapes.map { it.draftType(emptyList()) }
        val actual = resourceArguments.drop(count).map { requireNotNull(it.type).resolve().toTypeName() }
        if (expected != actual) {
            logger.error(
                "Resource operation projection arguments must match their native arguments: expected ${expected.joinToString()}.",
                owner,
            )
            return null
        }
        val references =
            owners.references(
                conversion.declarations + input.declarations,
                conversion.definitions.flatMap(TypeDefinition::referencedIds).toSet() + application.referencedDefinitions() +
                    input.referenced,
                owner,
            ) ?: return null
        return context(references) {
            val projections = context(TypeParameterBindings.from(emptyMap())) { shapes.map { it.draftProjection() } }
            adapter.operation(application.value, nativeTypes.map { it.toTypeName() } + expected, projections, input.type, input.use)
        }
    }

    /**
     * The input of an operation from its last contract argument: [Unit], or a closed application of a
     * `@TypewriterType`, whose portable type is computed here instead of by runtime reflection.
     */
    private fun operationInput(
        owner: KSClassDeclaration,
        type: KSType?,
    ): OperationInputShape? {
        if (type != null && !type.isError && type.declaration.qualifiedName?.asString() == Unit::class.qualifiedName) {
            return OperationInputShape(type.toTypeName(), null, emptyMap(), emptySet())
        }
        val declaration = type?.declaration as? KSClassDeclaration
        val conversion = type?.takeIf { !it.isError && !it.isMarkedNullable }?.let { KspTypeGraphConverter().convert(it) }
        if (declaration?.rawAnnotation(TypewriterType::class) == null ||
            conversion !is KspTypeConversionResult.Success ||
            conversion.root !is TypeUse.NamedWrapper
        ) {
            logger.error("Operation input must be Unit or a closed application of a @TypewriterType.", owner)
            return null
        }
        val use = conversion.root as TypeUse.NamedWrapper
        return OperationInputShape(type.toTypeName(), use.value, conversion.declarations, use.referencedDefinitions())
    }

    private fun validateOptions(): Boolean {
        val missing = listOf(ARTIFACT_OPTION, SOURCE_PART_OPTION).filter { options[it].isNullOrBlank() }
        missing.forEach { logger.error("Missing KSP option $it.") }
        val sourcePart = options[SOURCE_PART_OPTION]
        if (sourcePart != null && sourcePart.isNotBlank() && !GeneratedProviderIndex.SOURCE_PART.matches(sourcePart)) {
            logger.error("KSP option $SOURCE_PART_OPTION must be a letter followed by letters, digits or underscores.")
            return false
        }
        return missing.isEmpty()
    }

    /** Reports a malformed `@TypewriterType` id at this declaration instead of failing the KSP run. */
    private fun KSClassDeclaration.hasValidTypeIdentity(): Boolean {
        if (typeDefinitionIdentity() != null) return true
        logger.error("Typewriter type ids must be UUIDs.", this)
        return false
    }
}

/** The native and portable input of one operation object, with the declarations its portable type mentions. */
private class OperationInputShape(
    val type: TypeName,
    val use: NamedTypeUse?,
    val declarations: Map<TypeDefinitionId, KSClassDeclaration>,
    val referenced: Set<TypeDefinitionId>,
)

/** A validation result whose [value] may itself be absent. */
private class Validated<T>(
    val value: T,
)

/** The reference contract side of a link field or of a list or set of links; null for every other field. */
context(parameters: TypeParameterResolver)
private fun KSType.sdkLink(): SdkLink? {
    val container = declaration as? KSClassDeclaration ?: return null
    val collection = container isOneOf KnownTypes.lists || container isOneOf KnownTypes.sets
    val reference = if (collection) arguments.singleOrNull()?.type?.resolve() ?: return null else this
    if (!(reference.declaration isType Ref::class.asClassName())) return null
    val endpoint =
        reference.arguments[0]
            .type
            ?.resolve()
            ?.declaration as? KSClassDeclaration ?: return null
    val generated = endpoint.rawAnnotation(TypewriterGeneratedEndpoint::class) ?: return null
    return SdkLink(
        owning = generated.argument("owning") == true,
        slot = generated.enumArgumentOrNull<EndpointSlot>("slot") ?: return null,
        collection = collection,
        elementType =
            reference.arguments[1]
                .type
                ?.resolve()
                ?.toTypeName(parameters) ?: return null,
    )
}

/** Whether this is the placement type or one of its subtypes. */
private fun KSType.isPlacement(): Boolean {
    val type = declaration as? KSClassDeclaration ?: return false
    return type isType TypewriterApi.Placement || type.implements(TypewriterApi.Placement)
}

private data class EffectiveAccessorField(
    val field: OwnedFieldDeclaration,
    val type: KSType,
)

private data class RelationEndpointSource(
    val name: String,
    val slot: EndpointSlot,
    val resourceType: KSType,
    val resource: ResourceMatchTemplate,
    val cardinality: EndpointCardinality,
    val onDelete: RelationDeletePolicy,
) {
    fun toEndpoint(): SdkEndpoint = SdkEndpoint(name, slot, resourceType.toTypeName(), resource, cardinality, onDelete)
}

private fun discoverEndpointBindings(
    root: NamedTypeTemplate,
    definitions: Map<TypeDefinitionId, TypeDefinition>,
): List<EndpointBindingTemplate> {
    val bindings = mutableListOf<EndpointBindingTemplate>()

    fun visit(
        template: TypeTemplate,
        path: List<FieldPatternSegment>,
        containsCollection: Boolean,
        valueOwner: TypeDefinitionId,
        stack: Set<Pair<TypeDefinitionId, Boolean>>,
    ) {
        when (template) {
            is TypeTemplate.NullableWrapper -> {
                visit(template.value.value, path, containsCollection, valueOwner, stack)
            }

            // A function stores a Formula, a core record this module does not declare, so it adds no binding here.
            is TypeTemplate.ParameterWrapper, is TypeTemplate.ScalarWrapper, is TypeTemplate.FunctionWrapper -> {}

            is TypeTemplate.NamedWrapper -> {
                val definition = definitions[template.value.definition] ?: return
                val substitutions =
                    definition.parameters
                        .map(TypeParameter::key)
                        .zip(template.value.arguments)
                        .toMap()
                when (val representation = definition.representation) {
                    is RepresentationTemplate.LinkWrapper -> {
                        bindings +=
                            EndpointBindingTemplate(
                                endpoint = representation.value.endpoint,
                                containingResource = root,
                                valueOwner = valueOwner,
                                relativePath = RelativeFieldPattern(segments = path),
                                target = representation.value.target.mapTemplate { it.substitute(substitutions) },
                                containsCollection = containsCollection,
                            )
                    }

                    is RepresentationTemplate.RecordWrapper -> {
                        val key = template.value.definition to containsCollection
                        if (key in stack) return
                        val nestedStack = stack + key
                        representation.value.fields.forEach { field ->
                            visit(
                                field.type.substitute(substitutions),
                                path + FieldPatternSegment.field(field.owner.name),
                                containsCollection,
                                field.owner.definition,
                                nestedStack,
                            )
                        }
                    }

                    is RepresentationTemplate.SequenceWrapper -> {
                        visit(
                            representation.value.item.substitute(substitutions),
                            path + FieldPatternSegment.ITEMS,
                            true,
                            valueOwner,
                            stack,
                        )
                    }

                    is RepresentationTemplate.MappingWrapper -> {
                        visit(representation.value.key.substitute(substitutions), path + FieldPatternSegment.KEYS, true, valueOwner, stack)
                        visit(
                            representation.value.value.substitute(substitutions),
                            path + FieldPatternSegment.VALUES,
                            true,
                            valueOwner,
                            stack,
                        )
                    }

                    is RepresentationTemplate.ScalarWrapper -> {}

                    else -> {
                        unknownVariant(representation)
                    }
                }
            }

            else -> {
                unknownVariant(template)
            }
        }
    }

    visit(root.template, emptyList(), false, root.definition, emptySet())
    return bindings.distinct()
}

/** What a relation endpoint admits, or why an author's endpoint type admits nothing. */
private sealed interface EndpointMatch {
    data class Ready(
        val match: ResourceMatchTemplate,
    ) : EndpointMatch

    data class Rejected(
        val reason: String,
    ) : EndpointMatch
}

/**
 * What the relation endpoint resource [declaration], written as this type, admits: every resource of its definition
 * when every argument is a star, otherwise its type. A star beside a written argument is rejected.
 */
private fun KSType.endpointMatch(
    declaration: KSClassDeclaration,
    declarations: MutableMap<TypeDefinitionId, KSClassDeclaration>,
): EndpointMatch =
    when (starShape()) {
        StarShape.EVERY -> {
            val identity = declaration.typeDefinitionIdentity() ?: return EndpointMatch.Rejected(MALFORMED_ENDPOINT_ID)
            declarations[identity] = declaration
            EndpointMatch.Ready(ResourceMatchTemplate.DefinitionWrapper(identity))
        }

        StarShape.MIXED -> {
            EndpointMatch.Rejected("Relation endpoint resources take a star for every argument or for none.")
        }

        StarShape.NONE -> {
            when (val template = endpointTemplate(declarations)) {
                is EndpointTemplate.Ready -> EndpointMatch.Ready(ResourceMatchTemplate.TypeWrapper(template.template))
                is EndpointTemplate.Rejected -> EndpointMatch.Rejected(template.reason)
            }
        }
    }

/** The definitions this match names: those of its type, or the definition it admits every resource of. */
private fun ResourceMatchTemplate.referencedDefinitions(): Set<TypeDefinitionId> =
    when (this) {
        is ResourceMatchTemplate.TypeWrapper -> value.referencedDefinitions()
        is ResourceMatchTemplate.DefinitionWrapper -> setOf(value)
        else -> emptySet()
    }

/** The portable template of a relation endpoint resource, or why an author's endpoint type has none. */
private sealed interface EndpointTemplate {
    data class Ready(
        val template: TypeTemplate,
    ) : EndpointTemplate

    data class Rejected(
        val reason: String,
    ) : EndpointTemplate
}

/**
 * The portable template of a relation endpoint resource. Records each named declaration in [declarations], so the
 * relation can reference the generated definition that owns its id. Rejected when a declaration has a malformed type
 * id, an argument is a star, or an argument names a type alias or another type that is neither a class nor a
 * declaration's parameter.
 */
private fun KSType.endpointTemplate(declarations: MutableMap<TypeDefinitionId, KSClassDeclaration>): EndpointTemplate {
    (declaration as? KSTypeParameter)?.let { parameter -> return parameterEndpointTemplate(parameter, declarations) }
    val declaration = declaration as? KSClassDeclaration ?: return EndpointTemplate.Rejected(NOT_CLASS_OR_PARAMETER)
    portableScalarKind()?.let { scalar -> return EndpointTemplate.Ready(scalar.template.withNullability(this)) }
    val identity =
        when {
            declaration isOneOf KnownTypes.lists -> {
                StandardTypes.list
            }

            declaration isOneOf KnownTypes.sets -> {
                StandardTypes.set
            }

            declaration isOneOf KnownTypes.maps -> {
                StandardTypes.map
            }

            else -> {
                (declaration.typeDefinitionIdentity() ?: return EndpointTemplate.Rejected(MALFORMED_ENDPOINT_ID))
                    .also { declarations[it] = declaration }
            }
        }
    val arguments =
        arguments.map { argument ->
            argument.type
                ?.takeUnless { argument.variance == Variance.STAR }
                ?.resolve()
                ?.endpointTemplate(declarations)
                ?: EndpointTemplate.Rejected(NESTED_ENDPOINT_STAR)
        }
    arguments.filterIsInstance<EndpointTemplate.Rejected>().firstOrNull()?.let { return it }
    val templates = arguments.map { (it as EndpointTemplate.Ready).template }
    return EndpointTemplate.Ready(identity.template(templates).withNullability(this))
}

/** The template of an endpoint argument that names a type parameter of the declaration that owns it. */
private fun KSType.parameterEndpointTemplate(
    parameter: KSTypeParameter,
    declarations: MutableMap<TypeDefinitionId, KSClassDeclaration>,
): EndpointTemplate {
    val owner = parameter.parentDeclaration as? KSClassDeclaration ?: return EndpointTemplate.Rejected(NOT_CLASS_OR_PARAMETER)
    val index = owner.typeParameters.indexOf(parameter)
    require(index >= 0) { "Relation endpoint parameters must belong to their declaration." }
    val identity = owner.typeDefinitionIdentity() ?: return EndpointTemplate.Rejected(MALFORMED_ENDPOINT_ID)
    declarations[identity] = owner
    return EndpointTemplate.Ready(ParameterKey(owner = identity, index = index).template.withNullability(this))
}

private const val MALFORMED_ENDPOINT_ID = "Relation endpoint resources require valid Typewriter type ids."
private const val NOT_CLASS_OR_PARAMETER = "Relation endpoint arguments must use class or parameter types."
private const val NESTED_ENDPOINT_STAR = "Relation endpoint resources take stars only as their own arguments, never inside one."

private fun TypeTemplate.withNullability(type: KSType): TypeTemplate = if (type.isMarkedNullable) this.nullable() else this

/**
 * Whether every type this declaration's graph reaches resolves. Declarations of this compilation and the cases of a
 * sealed declaration are followed, since the converter walks into their fields: a record nested in a list or a case
 * can name an endpoint a later round generates.
 */
private fun KSClassDeclaration.isTypeGraphReady(visited: MutableSet<KSClassDeclaration> = mutableSetOf()): Boolean {
    if (!visited.add(this)) return true
    val references =
        sequence {
            yieldAll(superTypes)
            typeParameters.forEach { parameter -> yieldAll(parameter.bounds) }
            primaryConstructor?.parameters?.forEach { parameter -> yield(parameter.type) }
            getAllProperties().forEach { property -> yield(property.type) }
        }
    return references.all { reference -> runCatching { reference.resolve().isResolvedTypeGraph(visited) }.getOrDefault(false) } &&
        getSealedSubclasses().all { case -> case.origin.name != "KOTLIN" || case.isTypeGraphReady(visited) }
}

/** Star projections count as resolved, so the converter reports them at their declaration instead of deferring forever. */
internal fun KSType.isResolvedTypeGraph(visited: MutableSet<KSClassDeclaration> = mutableSetOf()): Boolean =
    !isError &&
        (declaration as? KSClassDeclaration)?.let { source ->
            source.origin.name != "KOTLIN" || source.isTypeGraphReady(visited)
        } != false &&
        arguments.all { argument ->
            argument.variance == Variance.STAR || argument.type?.resolve()?.isResolvedTypeGraph(visited) == true
        }

private val SEARCH_KEY = Regex("[a-z][a-z0-9]*")

/** The search keyword editors use for their type selector, such as `type:Book`; no resource type may claim it. */
private const val RESERVED_SEARCH_KEY = "type"

/** Whether this display icon is inline SVG markup rather than a malformed Iconify name. */
private fun String.isSvgMarkup(): Boolean = trim().let { it.startsWith("<") && it.contains("<svg", ignoreCase = true) }

private const val ARTIFACT_OPTION = "typewriter.artifactId"
private const val SOURCE_PART_OPTION = "typewriter.sourcePart"
private const val CLAIM_DEPENDENCY_CLOSURE_OPTION = "typewriter.claimDependencyClosure"

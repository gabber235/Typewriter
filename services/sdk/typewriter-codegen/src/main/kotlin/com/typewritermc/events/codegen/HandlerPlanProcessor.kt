package com.typewritermc.events.codegen

import com.google.devtools.ksp.ApiFeatures
import com.google.devtools.ksp.isPrivate
import com.google.devtools.ksp.processing.KSPLogger
import com.google.devtools.ksp.processing.Resolver
import com.google.devtools.ksp.symbol.ClassKind
import com.google.devtools.ksp.symbol.KSAnnotated
import com.google.devtools.ksp.symbol.KSClassDeclaration
import com.google.devtools.ksp.symbol.KSFunctionDeclaration
import com.google.devtools.ksp.symbol.KSType
import com.google.devtools.ksp.symbol.KSTypeAlias
import com.google.devtools.ksp.symbol.KSTypeParameter
import com.google.devtools.ksp.symbol.KSValueParameter
import com.google.devtools.ksp.symbol.Modifier
import com.google.devtools.ksp.symbol.Variance
import com.google.devtools.ksp.validate
import com.squareup.kotlinpoet.ANY
import com.squareup.kotlinpoet.ClassName
import com.squareup.kotlinpoet.CodeBlock
import com.squareup.kotlinpoet.FunSpec
import com.squareup.kotlinpoet.KModifier
import com.squareup.kotlinpoet.LIST
import com.squareup.kotlinpoet.MemberName
import com.squareup.kotlinpoet.ParameterizedTypeName
import com.squareup.kotlinpoet.ParameterizedTypeName.Companion.parameterizedBy
import com.squareup.kotlinpoet.PropertySpec
import com.squareup.kotlinpoet.STAR
import com.squareup.kotlinpoet.TypeName
import com.squareup.kotlinpoet.TypeSpec
import com.squareup.kotlinpoet.WildcardTypeName
import com.squareup.kotlinpoet.asClassName
import com.squareup.kotlinpoet.joinToCode
import com.squareup.kotlinpoet.ksp.toClassName
import com.squareup.kotlinpoet.ksp.toTypeName
import com.typewritermc.codegen.GeneratedFile
import com.typewritermc.codegen.GeneratedOutput
import com.typewritermc.codegen.argument
import com.typewritermc.codegen.implements
import com.typewritermc.codegen.isPlatform
import com.typewritermc.codegen.rawAnnotation
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.imprint.EntryTypeId
import com.typewritermc.imprint.HandledEntriesMetadata
import com.typewritermc.imprint.HandledEntriesMetadataCodec
import com.typewritermc.imprint.IMPRINT_HANDLED_ENTRIES_PATH
import com.typewritermc.live.codegen.LiveProcessor
import com.typewritermc.live.codegen.LiveType
import com.typewritermc.live.codegen.OPEN_LIVE_TYPE
import com.typewritermc.live.codegen.expanded
import com.typewritermc.live.codegen.liveRefusal
import com.typewritermc.live.codegen.liveType
import com.typewritermc.live.codegen.returnedLive
import com.typewritermc.live.codegen.typeId
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.canonicalText
import com.typewritermc.types.codegen.SdkNames
import com.typewritermc.types.ksp.typeDefinitionIdentity
import kotlin.reflect.KClass
import com.typewritermc.codegen.TypewriterApi as Api

/**
 * Emits a handler plan for each top level `@Rule` function: an engine part that names the event it takes, describes
 * each parameter as a `Param`, and calls the function with the values the runtime resolved. A `Verdict` return makes a
 * `VerdictHandler`, a `Unit` return an `AfterHandler`, a live value a `LiveWriter`. A handler on a subscribed event (`Tick<EveryTick>`) records its
 * subscription type as the plan's `HandlerSubscription`, the (event, subscription type) pair the runtime builds demand from:
 * a Kotlin object is one subscription, an entry type one per published entry; any other subscription type is rejected.
 * A handler on a `Triggered<X>` step takes `TriggeredEvent<X>`, and its plan's first `Param.Triggered` asks the runtime
 * for the step to call it on. A parameter named like a field of the entries it reads is rejected: entry values are read
 * through the generated accessors.
 *
 * A plan is named by its handler's whole receiver and the function, such as `TriggeredVaultEntry_greetHandler`, so
 * handlers named alike on different receivers each get their own plan; overloads on one receiver are rejected.
 *
 * The entries a handler gives behaviour, its triggered entry, its entry subscription and the entries of its candidates,
 * are recorded for the source part in [IMPRINT_HANDLED_ENTRIES_PATH], so the manifest can tell which part runs an entry.
 */
internal class HandlerPlanProcessor(
    private val output: GeneratedOutput,
    private val engineParts: EnginePartProviderProcessor,
    private val live: LiveProcessor,
    private val logger: KSPLogger,
    private val apiFeatures: ApiFeatures,
) {
    private val seen = mutableSetOf<String>()
    private val maintained = MaintainedRuleProcessor(output, engineParts, live, logger)

    /** Each plan name with the handler it was generated for, so two handlers never share one plan. */
    private val plans = mutableMapOf<String, String>()

    /** The canonical type id of every entry this source part's handlers give behaviour. */
    private val handledEntries = sortedSetOf<String>()

    fun process(resolver: Resolver): List<KSAnnotated> {
        val deferred = mutableListOf<KSAnnotated>()
        resolver
            .getSymbolsWithAnnotation(Api.Rule.canonicalName)
            .filterIsInstance<KSFunctionDeclaration>()
            .forEach { function ->
                if (!function.validate(apiFeatures = apiFeatures)) {
                    deferred += function
                    return@forEach
                }
                if (seen.add(function.signature())) context(resolver) { plan(function) }
            }
        return deferred
    }

    context(resolver: Resolver)
    private fun plan(function: KSFunctionDeclaration) {
        val receiverType = function.extensionReceiver?.resolve()
        if (receiverType != null && maintained.accepts(receiverType)) {
            maintained.generate(function)
            return
        }
        // The declaration without a usable id already has its own error.
        if (function.returnedLive()?.let { it.id == null && !it.generic } == true) return
        val site = site(function) ?: return
        val receiver = site.receiver
        val declared = params(function, site) ?: return
        live.rule(function)
        val triggered = receiver.triggeredEntry()
        val params = listOfNotNull(triggered?.let { receiver.triggeredParam() }) + declared
        val plan = planName(function) ?: return
        val kind = site.kind
        val eventType = eventType(receiver, checkNotNull(receiver.boundClass()), site.generic)
        val type = planType(PlanShape(plan, kind, eventType, params, site.subscription), function, receiver)
        if (output.write(GeneratedFile.builder(plan.packageName, plan.simpleName).addType(type).build(), function)) {
            engineParts.provideGenerated(plan, listOf(kind, Api.HandlerPlan, Api.EnginePart), function)
            handledEntries += handledEntryIds(function, site)
            triggered?.let { declareInputs(plan, it, function) }
        }
    }

    private fun KSType.triggeredParam(): CodeBlock =
        CodeBlock.of(
            "%T.Triggered(%M<%T>())",
            Api.Param,
            MemberName("kotlin.reflect", "typeOf"),
            checkNotNull(arguments.single().type).resolve().bounded(),
        )

    /** Whether [this] handler of a step runs only for a player: it asks for them, or for something of theirs. */
    private fun KSFunctionDeclaration.asksForPlayer(): Boolean =
        (contextParameters.map { it.type } + parameters.map { it.type }).map { it.resolve().expanded() }.any { type ->
            val asked = (type.declaration as? KSClassDeclaration)?.takeUnless { type.isMarkedNullable }
            asked != null && (asked.qualifiedName?.asString() == Api.Protagonist.canonicalName || asked.implements(Api.OfProtagonist))
        }

    /** Says that every link into an [entry] fills in the player its handler [function] runs for, when it runs for one. */
    private fun declareInputs(
        plan: ClassName,
        entry: KSClassDeclaration,
        function: KSFunctionDeclaration,
    ) {
        if (!function.asksForPlayer()) return
        val provider = ClassName(plan.packageName, "${plan.simpleName}GeneratedDynamicProvider")
        val type =
            TypeSpec
                .classBuilder(provider)
                .addSuperinterface(Api.GeneratedDynamicProvider)
                .addFunction(
                    FunSpec
                        .builder("register")
                        .addModifiers(KModifier.OVERRIDE)
                        .receiver(Api.Dynamics)
                        .addStatement(
                            "takes(%T.id, %S, %T.id.%M())",
                            SdkNames.of(entry).definition,
                            PROTAGONIST,
                            Api.ProtagonistDefinition,
                            MemberName("com.typewritermc.types", "use", isExtension = true),
                        ).build(),
                ).build()
        output.provide(
            GeneratedFile.builder(provider.packageName, provider.simpleName).addType(type).build(),
            provider,
            GeneratedProviderKind.Dynamic,
            function,
        )
    }

    /** Writes the entries this source part's handlers give behaviour; a part without such handlers writes nothing. */
    fun finish() {
        if (handledEntries.isEmpty()) return
        output.resource(
            IMPRINT_HANDLED_ENTRIES_PATH,
            HandledEntriesMetadataCodec.encode(HandledEntriesMetadata(handledEntries.map(::EntryTypeId))),
        )
    }

    /**
     * The canonical type ids of the entries [function] gives behaviour: the triggered entry of its receiver, its entry
     * subscription, and each candidate's entry.
     */
    private fun handledEntryIds(
        function: KSFunctionDeclaration,
        site: HandlerSite,
    ): List<String> {
        val candidates =
            function.parameters.mapNotNull { parameter ->
                val type = parameter.type.resolve()
                if (type.declaration.qualifiedName?.asString() != Api.Candidate.canonicalName) return@mapNotNull null
                type.arguments
                    .singleOrNull()
                    ?.type
                    ?.resolve()
                    ?.boundClass()
            }
        val subscribed = (site.subscription as? Subscription.Entries)?.declaration
        return (listOfNotNull(site.receiver.triggeredEntry(), subscribed) + candidates)
            .mapNotNull { it.typeDefinitionIdentity()?.canonicalText }
    }

    /** What [function]'s declaration says of its plan: its receiver, phase and subscription; null, reported, when the plan cannot run it. */
    context(resolver: Resolver)
    private fun site(function: KSFunctionDeclaration): HandlerSite? {
        if (!callable(function)) return null
        val receiver = eventReceiver(function) ?: return null
        val kind = kind(function) ?: return null
        val generic = receiver.declaration as? KSTypeParameter
        val subscribed = generic == null && checkNotNull(receiver.boundClass()).implements(Api.SubscribedEvent)
        val subscription = if (subscribed) receiver.subscription() else null
        val rejection =
            liveWriterRejection(function, receiver, subscription) ?: siteRejection(function, receiver, subscribed, subscription)
        if (rejection == null) return HandlerSite(receiver, generic, subscription, kind)
        logger.error(rejection, function)
        return null
    }

    /** Why [function] cannot write the live value it returns, or null when it can or returns none. */
    private fun liveWriterRejection(
        function: KSFunctionDeclaration,
        receiver: KSType,
        subscription: Subscription?,
    ): String? =
        when {
            function.returnedLive() == null -> null
            function.liveRefusal() != null -> function.liveRefusal()
            Modifier.SUSPEND in function.modifiers -> "A live writer runs on the thread that owns the players, so it cannot suspend."
            receiver.triggeredEntry() != null || (subscription as? Subscription.Stored)?.live == true -> LIVE_WRITER_EVENT
            else -> function.unnamedKey(receiver)
        }

    /**
     * What a writer that returns null leaves open. No value is only a fact about one key, so its event and parameters
     * must name each: by the key's own name, or as the only identity of its kind.
     */
    private fun KSFunctionDeclaration.unnamedKey(receiver: KSType): String? {
        val written = returnedLive()?.takeIf { returnType?.resolve()?.isMarkedNullable == true } ?: return null
        val roles =
            receiver
                .boundClass()
                ?.getAllProperties()
                .orEmpty()
                .map { it.simpleName.asString() to it.type.resolve() }
                .toList()
        val asked = (contextParameters.map { it.type.resolve() } + parameters.map { it.type.resolve() })
        val keys = written.keys.map { it.name to it.type }
        val unnamed =
            keys.firstOrNull { (name, type) ->
                val alike = keys.count { it.second.sameKind(type) }
                val given = asked.count { it.sameKind(type) }
                val raised =
                    roles
                        .filter {
                            it.second.makeNotNullable().isAssignableFrom(
                                type,
                            ) || it.second.sameKind(type)
                        }.map { it.first }
                val single = alike == 1 && (given == 1 || (given == 0 && raised.size == 1))
                !single && name !in raised && type.declaration.qualifiedName?.asString() != Api.Engine.canonicalName
            } ?: return null
        return "A live writer that can return null must be told every key: " +
            "${written.name}.${unnamed.first} is not in its event or parameters."
    }

    private fun KSType.sameKind(other: KSType): Boolean =
        declaration.qualifiedName?.asString() == other.declaration.qualifiedName?.asString()

    private fun siteRejection(
        function: KSFunctionDeclaration,
        receiver: KSType,
        subscribed: Boolean,
        subscription: Subscription?,
    ): String? =
        when {
            function.returnsWrite() && (subscription as? Subscription.Stored)?.live != false -> {
                "A transaction result requires a stored event."
            }

            !function.returnsWrite() && receiver.declaration.qualifiedName?.asString() == ELAPSED -> {
                "The realm runs a handler of Elapsed, so it must return a transaction."
            }

            subscribed && subscription == null -> {
                "A subscribed event's subscription must be a Typewriter type object or an entry type."
            }

            receiver.triggeredEntry() != null && !receiver.triggeredArgumentsOpen() -> {
                "A Triggered step's entry type arguments must be `*` or type parameters of the handler."
            }

            subscription?.watched != null && function.candidates() != 1 -> {
                "A handler on a watched formula takes one Candidate, whose formula it watches."
            }

            else -> {
                null
            }
        }

    /** The plan class of [function], named by its whole receiver; null, reported, when another handler already has it. */
    private fun planName(function: KSFunctionDeclaration): ClassName? {
        val receiver = checkNotNull(function.extensionReceiver).resolve()
        val plan = ClassName(function.packageName.asString(), "${receiver.planPrefix()}_${function.simpleName.asString()}Handler")
        val claimed = plans.putIfAbsent(plan.canonicalName, function.signature())
        if (claimed == null || claimed == function.signature()) return plan
        logger.error(
            "Handler `${function.simpleName.asString()}` would share the plan ${plan.simpleName} with another handler on the same " +
                "receiver; rename one of them.",
            function,
        )
        return null
    }

    /** The handler's identity across rounds: its name, receiver and parameter types, so overloads differ. */
    private fun KSFunctionDeclaration.signature(): String =
        "${qualifiedName?.asString()}(${extensionReceiver?.resolve()?.planPrefix()}; " +
            "${(contextParameters.map { it.type.resolve() } + parameters.map { it.type.resolve() }).joinToString { type ->
                type.declaration.qualifiedName
                    ?.asString()
                    .orEmpty()
            }})"

    /**
     * The receiver's part of a plan name: its class, or a type parameter's bound, followed by each type argument's own
     * prefix, so `Triggered<VaultEntry>` gives `TriggeredVaultEntry` and `Tick<EveryTick>` gives `TickEveryTick`.
     */
    private fun KSType.planPrefix(): String {
        val own = boundClass()?.simpleName?.asString().orEmpty()
        val meant = expanded()
        if (meant.declaration !is KSClassDeclaration) return own
        return own +
            meant.arguments.joinToString("") { argument ->
                argument.type
                    ?.resolve()
                    ?.planPrefix()
                    .orEmpty()
            }
    }

    /** The event a plan takes: `TriggeredEvent<X>` for a `Triggered<X>` receiver, the event class of a generic one, else the receiver. */
    private fun eventType(
        receiver: KSType,
        event: KSClassDeclaration,
        generic: KSTypeParameter?,
    ): TypeName =
        when {
            receiver.triggeredEntry() != null -> {
                Api.TriggeredEvent.parameterizedBy((receiver.bounded() as ParameterizedTypeName).typeArguments.single())
            }

            generic != null -> {
                event.starred()
            }

            else -> {
                receiver.bounded().copy(nullable = false)
            }
        }

    /** Whether the plan can call [function]: a top level function that is not private; reported otherwise. */
    private fun callable(function: KSFunctionDeclaration): Boolean {
        val reason =
            when {
                function.parentDeclaration != null -> "A handler must be a top level function, so its plan can call it."
                function.isPrivate() -> "A handler must not be private, so its plan can call it."
                else -> return true
            }
        logger.error(reason, function)
        return false
    }

    /** Whether every type argument of this `Triggered<X<...>>` receiver's entry is `*` or a type parameter. */
    private fun KSType.triggeredArgumentsOpen(): Boolean =
        arguments
            .single()
            .type
            ?.resolve()
            ?.arguments
            .orEmpty()
            .all { it.variance == Variance.STAR || it.type?.resolve()?.declaration is KSTypeParameter }

    /** [function]'s receiver type when it is an event or a `Triggered` step; null, reported, otherwise. */
    private fun eventReceiver(function: KSFunctionDeclaration): KSType? {
        val receiver = function.extensionReceiver?.resolve()
        if (receiver?.boundClass()?.isEvent() != true && receiver?.triggeredEntry() == null) {
            logger.error("A handler's receiver must be an event or a Triggered step.", function)
            return null
        }
        return receiver
    }

    /**
     * Whether [function] is a verdict handler (returns a `Verdict`) rather than an after handler (returns
     * `Unit`); null, reported, otherwise.
     */
    private fun KSFunctionDeclaration.returnsWrite(): Boolean {
        val result = returnType?.resolve()?.declaration as? KSClassDeclaration ?: return false
        return result.qualifiedName?.asString() == storedCall.canonicalName || result.implements(storedCall)
    }

    /** The plan [function]'s return type makes it; null, reported, when it returns anything else. */
    private fun kind(function: KSFunctionDeclaration): ClassName? {
        if (function.returnsWrite()) return storedHandler
        if (function.returnedLive() != null) return Api.LiveWriter
        return when (
            function.returnType
                ?.resolve()
                ?.declaration
                ?.qualifiedName
                ?.asString()
        ) {
            Api.Verdict.canonicalName -> {
                Api.VerdictHandler
            }

            "kotlin.Unit" -> {
                Api.AfterHandler
            }

            else -> {
                logger.error("A handler returns a Verdict to decide, Unit to run after the outcome, or a live value to write it.", function)
                null
            }
        }
    }

    /** The receiver of a handler and what follows from it: its type parameter, subscription and phase. */
    private data class HandlerSite(
        val receiver: KSType,
        val generic: KSTypeParameter?,
        val subscription: Subscription?,
        val kind: ClassName,
    ) {
        val verdict: Boolean get() = kind == Api.VerdictHandler
        val writesLive: Boolean get() = kind == Api.LiveWriter
    }

    /** The `Param` of each of [function]'s parameters; null, each rejected one reported, when any is rejected. */
    private fun params(
        function: KSFunctionDeclaration,
        site: HandlerSite,
    ): List<CodeBlock>? {
        val identities = mutableMapOf<ClassName, String>()
        val accessors = accessorsOf(function, site.receiver)
        val parameters =
            function.contextParameters.map { Triple(it.name?.asString().orEmpty(), it.type.resolve(), it as KSAnnotated) } +
                function.parameters.map { Triple(it.name?.asString().orEmpty(), it.type.resolve(), it as KSAnnotated) }
        val params =
            parameters.map { (name, type, parameter) ->
                val accessor = accessors[name]
                val planned =
                    if (accessor != null) {
                        ParamPlan.Rejected(
                            "A handler reads entry values through accessors: read `$accessor` in the body instead of a parameter.",
                        )
                    } else {
                        classify(type, name, site, identities)
                    }
                when (planned) {
                    is ParamPlan.Planned -> {
                        planned.code
                    }

                    is ParamPlan.Rejected -> {
                        logger.error(planned.reason, parameter)
                        null
                    }
                }
            }
        return if (null in params) null else params.filterNotNull()
    }

    /** One parameter's `Param`, or why it cannot be one. */
    private sealed interface ParamPlan {
        data class Planned(
            val code: CodeBlock,
        ) : ParamPlan

        data class Rejected(
            val reason: String,
        ) : ParamPlan
    }

    /**
     * The accessor that reads each field a handler could mean by a parameter's name: a field of the triggered entry reads
     * bare, a field of a candidate's entry on that candidate.
     */
    private fun accessorsOf(
        function: KSFunctionDeclaration,
        receiver: KSType,
    ): Map<String, String> {
        val candidates =
            function.parameters.mapNotNull { parameter ->
                val type = parameter.type.resolve()
                if (type.declaration.qualifiedName?.asString() != Api.Candidate.canonicalName) return@mapNotNull null
                val entry =
                    type.arguments
                        .singleOrNull()
                        ?.type
                        ?.resolve()
                        ?.boundClass() ?: return@mapNotNull null
                parameter.name?.asString()?.let { name -> entry to "$name." }
            }
        return (listOfNotNull(receiver.triggeredEntry()?.let { it to "" }) + candidates)
            .flatMap { (entry, prefix) ->
                entry.getAllProperties().map { it.simpleName.asString() to "$prefix${it.simpleName.asString()}" }
            }.reversed()
            .toMap()
    }

    /** What a generated plan class declares: its name, handler kind, event type, parameters and subscription. */
    private data class PlanShape(
        val name: ClassName,
        val kind: ClassName,
        val eventType: TypeName,
        val params: List<CodeBlock>,
        val subscription: Subscription?,
    )

    /** The generated plan class of [shape] for [function]: its event, parameters, subscription and run. */
    private fun planType(
        shape: PlanShape,
        function: KSFunctionDeclaration,
        receiver: KSType,
    ): TypeSpec {
        val (plan, kind, eventType, params, subscription) = shape
        val verdict = kind == Api.VerdictHandler
        val kClass = KClass::class.asClassName()
        val eventKClass =
            if (eventType is ParameterizedTypeName) {
                CodeBlock.of("%T::class as %T", eventType.rawType, kClass.parameterizedBy(eventType))
            } else {
                CodeBlock.of("%T::class", eventType)
            }
        // A Triggered receiver is the scope the runtime built for the event, resolved as the first value.
        val triggered = receiver.triggeredEntry() != null
        val offset = if (triggered) 1 else 0
        val arguments =
            function.parameters
                .mapIndexed {
                    index,
                    parameter,
                    ->
                    CodeBlock.of("values[%L] as %T", index + offset + function.contextParameters.size, parameter.type.resolve().bounded())
                }.joinToCode(", ")
        val target = if (triggered) CodeBlock.of("(values[0] as %T)", receiver.bounded().copy(nullable = false)) else CodeBlock.of("event")
        val directCall =
            CodeBlock.of(
                "%L.%M(%L)",
                target,
                MemberName(function.packageName.asString(), function.simpleName.asString()),
                arguments,
            )
        val contexts =
            function.contextParameters.mapIndexed { index, parameter ->
                CodeBlock.of("values[%L] as %T", index + offset, parameter.type.resolve().bounded())
            }
        val call = if (contexts.isEmpty()) directCall else CodeBlock.of("context(%L) { %L }", contexts.joinToCode(), directCall)
        return TypeSpec
            .classBuilder(plan)
            .addSuperinterface(kind.parameterizedBy(eventType))
            .addProperty(
                PropertySpec
                    .builder("event", kClass.parameterizedBy(eventType), KModifier.OVERRIDE)
                    .initializer(eventKClass)
                    .build(),
            ).addProperty(
                PropertySpec
                    .builder("params", LIST.parameterizedBy(Api.Param), KModifier.OVERRIDE)
                    .initializer("listOf(\n⇥%L\n⇤)", params.joinToCode(",\n"))
                    .build(),
            ).apply {
                if (verdict) {
                    addProperty(timeoutPolicy(function))
                }
                function.returnedLive()?.let {
                    addProperty(
                        PropertySpec
                            .builder("declaration", String::class, KModifier.OVERRIDE)
                            .initializer("%S", it.id)
                            .build(),
                    )
                }
                if (subscription != null) {
                    addProperty(
                        PropertySpec
                            .builder("subscription", Api.HandlerSubscription.copy(nullable = true), KModifier.OVERRIDE)
                            .initializer(subscription.plan())
                            .build(),
                    )
                }
            }.addFunction(runFunction(kind, eventType, call))
            .build()
    }

    /** The function the runtime calls on a plan of [kind], whose body is [call]. */
    private fun runFunction(
        kind: ClassName,
        eventType: TypeName,
        call: CodeBlock,
    ): FunSpec {
        val result =
            when (kind) {
                storedHandler -> storedCall.copy(nullable = true)
                Api.LiveWriter -> Api.Live.copy(nullable = true)
                Api.VerdictHandler -> Api.Verdict
                else -> null
            }
        val run =
            FunSpec
                .builder(if (kind == storedHandler || kind == Api.LiveWriter) "write" else "run")
                .addModifiers(KModifier.OVERRIDE)
                .addParameter("event", eventType)
                .addParameter("values", LIST.parameterizedBy(ANY.copy(nullable = true)))
        if (kind != Api.LiveWriter) run.addModifiers(KModifier.SUSPEND)
        if (result == null) return run.addStatement("%L", call).build()
        return run.returns(result).addStatement("return %L", call).build()
    }

    private fun timeoutPolicy(function: KSFunctionDeclaration): PropertySpec {
        val rule =
            function.annotations.single {
                it.annotationType
                    .resolve()
                    .declaration.qualifiedName
                    ?.asString() ==
                    Api.Rule.canonicalName
            }
        val policy =
            when (val value = rule.argument("onTimeout")) {
                is KSClassDeclaration -> value.simpleName.asString()
                is KSType -> value.declaration.simpleName.asString()
                else -> error("Missing timeout policy for ${function.qualifiedName}")
            }
        return PropertySpec
            .builder("onTimeout", Api.Timeout, KModifier.OVERRIDE)
            .initializer("%T.%N", Api.Timeout, policy)
            .build()
    }

    /**
     * The `Param.Candidate` of a `Candidate<E>` parameter of [type]. Each type argument of its entry is `*`, or the
     * handler's event, which narrows the candidates to entries about the occurring event; any other argument is rejected,
     * since the plan names the entry by its class and could not narrow to it.
     */
    private fun candidateParam(
        type: KSType,
        site: HandlerSite,
        optional: Boolean,
        name: String,
    ): ParamPlan {
        val entry =
            type.arguments
                .singleOrNull()
                ?.type
                ?.resolve()
        val entryClass = entry?.boundClass() ?: return ParamPlan.Rejected("A Candidate names the entry type it runs for.")
        val ofEvent =
            entry.arguments.map { argument ->
                val argumentType = argument.type?.resolve()
                when {
                    argument.variance == Variance.STAR || argumentType == null -> false
                    site.isEvent(argumentType) -> true
                    else -> return ParamPlan.Rejected("A Candidate's entry type arguments must be `*` or the handler's event.")
                }
            }
        val ofSubscription = (site.subscription as? Subscription.Entries)?.declaration?.qualifiedName == entryClass.qualifiedName
        val watches =
            when (val watch = watchOf(entryClass, site.subscription?.watched)) {
                null -> CodeBlock.of("")
                is ParamPlan.Rejected -> return watch
                is ParamPlan.Planned -> CodeBlock.of(", watches = %L", watch.code)
            }
        return ParamPlan.Planned(
            CodeBlock.of(
                "%T.Candidate(%M<%T>(), ofEvent = %L, ofSubscription = %L, optional = %L, name = %S%L)",
                Api.Param,
                MemberName("kotlin.reflect", "typeOf"),
                checkNotNull(entry).bounded(),
                true in ofEvent,
                ofSubscription,
                optional,
                name,
                watches,
            ),
        )
    }

    /**
     * The field of [entry] a handler on the [watched] formula is about: its one formula of that type. A formula that
     * reads the event it is asked for has nothing to read while nobody asks, so it cannot be watched.
     */
    private fun watchOf(
        entry: KSClassDeclaration,
        watched: LiveType?,
    ): ParamPlan? {
        val value =
            watched
                ?.type
                ?.arguments
                ?.single()
                ?.type
                ?.resolve()
                ?.expanded() ?: return null
        val formulas =
            entry
                .getAllProperties()
                .filter { property ->
                    val type = property.type.resolve().expanded()
                    type.declaration.qualifiedName?.asString() == Api.Var.canonicalName &&
                        type.arguments
                            .first()
                            .type
                            ?.resolve()
                            ?.expanded() == value &&
                        !type.isOpen()
                }.map { it.simpleName.asString() }
                .toList()
        val owner = entry.simpleName.asString()
        val kind = value.declaration.simpleName.asString()
        return when (formulas.size) {
            0 -> ParamPlan.Rejected("$owner has no $kind formula to watch.")
            1 -> ParamPlan.Planned(CodeBlock.of("%T.%N", SdkNames.of(entry).fields, formulas.single()))
            else -> ParamPlan.Rejected("$owner has more than one $kind formula to watch: ${formulas.joinToString()}.")
        }
    }

    private fun KSType.isOpen(): Boolean = declaration is KSTypeParameter || arguments.any { it.type?.resolve()?.isOpen() == true }

    private fun KSFunctionDeclaration.candidates(): Int =
        parameters.count {
            it.type
                .resolve()
                .declaration.qualifiedName
                ?.asString() == Api.Candidate.canonicalName
        }

    /** Whether [type] is this handler's event: its type parameter for a generic handler, its receiver otherwise. */
    private fun HandlerSite.isEvent(type: KSType): Boolean =
        if (generic != null) {
            (type.declaration as? KSTypeParameter)?.name?.asString() == generic.name.asString()
        } else {
            type.bounded().copy(nullable = false) == receiver.bounded().copy(nullable = false)
        }

    /** Why a handler of this kind cannot take the runtime's own input [name], or null when it can. */
    private fun HandlerSite.refuses(name: String?): String? =
        when {
            writesLive && name in OCCURRENCE_INPUTS -> {
                "A live writer takes identities and values; it runs for a key, not for an occurrence."
            }

            verdict && name == Api.Outcome.canonicalName -> {
                "A verdict handler decides the outcome, so only an after handler takes it."
            }

            else -> {
                null
            }
        }

    /** Why a live writer cannot take a [type], or null when it can or the handler is none. */
    private fun HandlerSite.refusesToSample(type: KSClassDeclaration?): String? =
        when {
            !writesLive || type == null -> {
                null
            }

            type.qualifiedName?.asString() == Api.HasChat.canonicalName || type.implements(Api.HasChat) -> {
                "A live writer only samples, so it cannot take something that acts on the game."
            }

            type.implements(Api.Live) || type.implements(Api.Stored) -> {
                "A live writer cannot read a live or stored value. Work one value out from others in a derive."
            }

            else -> {
                null
            }
        }

    /** Why no handler can take this live value, or null when one can. */
    private fun LiveType.unreadable(): String? =
        when {
            watched -> "What a watched formula gives is told by its Added, Changed and Removed."
            generic && id == null -> OPEN_LIVE_TYPE
            else -> null
        }

    /** The `Param` of [parameter], or why it cannot be one. The order of the checks is the classification order. */
    private fun classify(
        type: KSType,
        role: String,
        site: HandlerSite,
        identities: MutableMap<ClassName, String>,
    ): ParamPlan {
        val optional = type.isMarkedNullable
        val declaration = type.expanded().declaration
        val name = declaration.qualifiedName?.asString()
        val classDeclaration = declaration as? KSClassDeclaration
        val refusal = site.refuses(name) ?: site.refusesToSample(classDeclaration) ?: type.liveType()?.unreadable()
        if (refusal != null) return ParamPlan.Rejected(refusal)
        return when {
            name == Api.Candidate.canonicalName -> {
                candidateParam(type, site, optional, role)
            }

            name == Api.EventOrigin.canonicalName -> {
                ParamPlan.Planned(CodeBlock.of("%T.Origin(optional = %L)", Api.Param, optional))
            }

            name == Api.Outcome.canonicalName -> {
                ParamPlan.Planned(CodeBlock.of("%T.Outcome", Api.Param))
            }

            classDeclaration == null -> {
                ParamPlan.Rejected(UNMATCHED)
            }

            name == Api.Identity.canonicalName || classDeclaration.implements(Api.Identity) -> {
                identityParam(type, role, site, identities, classDeclaration)
            }

            site.subscription?.isA(classDeclaration) == true -> {
                ParamPlan.Planned(
                    CodeBlock.of("%T.Subscription(%T::class, optional = %L)", Api.Param, classDeclaration.toClassName(), optional),
                )
            }

            else -> {
                ParamPlan.Planned(
                    CodeBlock.of("%T.Value(%S, %M<%T>())", Api.Param, role, MemberName("kotlin.reflect", "typeOf"), type.bounded()),
                )
            }
        }
    }

    private fun identityParam(
        type: KSType,
        role: String,
        site: HandlerSite,
        identities: MutableMap<ClassName, String>,
        declaration: KSClassDeclaration,
    ): ParamPlan {
        val fields =
            site.receiver
                .boundClass()
                ?.getAllProperties()
                ?.filter { type.makeNotNullable().isAssignableFrom(it.type.resolve().makeNotNullable()) }
                ?.map { it.simpleName.asString() }
                ?.sorted()
                ?.toList()
                .orEmpty()
        if (fields.size > 1) {
            if (role !in fields) {
                return ParamPlan.Rejected("Ambiguous identity for $role. Use one of the event roles: ${fields.joinToString()}.")
            }
            return ParamPlan.Planned(
                CodeBlock.of(
                    "%T.Identity(%M<%T>(), role = %S)",
                    Api.Param,
                    MemberName("kotlin.reflect", "typeOf"),
                    type.bounded(),
                    role,
                ),
            )
        }
        val previous = identities.putIfAbsent(declaration.toClassName(), role)
        if (previous != null) {
            return ParamPlan.Rejected("Ambiguous identity binding for $role and $previous. Specify distinct roles.")
        }
        return ParamPlan.Planned(
            CodeBlock.of(
                "%T.Identity(%M<%T>()%L)",
                Api.Param,
                MemberName("kotlin.reflect", "typeOf"),
                type.bounded(),
                fields.singleOrNull()?.let { CodeBlock.of(", role = %S", it) } ?: CodeBlock.of(""),
            ),
        )
    }

    /**
     * The subscription type of this subscribed event receiver: its type argument that the event is subscribed by,
     * when that argument is an object that is a Typewriter type or an entry class. Null for a type parameter or any
     * other class, which publication could not turn into subscriptions, and for an object that is no Typewriter type,
     * which the event carrying it could not hold as a catalog value.
     */
    context(resolver: Resolver)
    private fun KSType.subscription(): Subscription? {
        val stored = "com.typewritermc.stored"
        if (declaration.qualifiedName?.asString() in setOf("$stored.Added", "$stored.Changed", "$stored.Removed", "$stored.Elapsed")) {
            return storedSubscription()
        }
        val argument =
            arguments
                .mapNotNull { it.type?.resolve() }
                .firstOrNull { isSubscribedBy(it) } ?: return null
        val declaration = argument.declaration as? KSClassDeclaration ?: return null
        return when {
            declaration.classKind == ClassKind.OBJECT && declaration.rawAnnotation(TypewriterType::class) != null -> {
                Subscription.Object(declaration)
            }

            declaration.classKind == ClassKind.CLASS && declaration.implements(Api.Entry) -> {
                Subscription.Entries(declaration)
            }

            else -> {
                null
            }
        }
    }

    context(resolver: Resolver)
    private fun KSType.storedSubscription(): Subscription? {
        val stored = "com.typewritermc.stored"
        val row =
            arguments
                .singleOrNull()
                ?.type
                ?.resolve()
                ?.expanded() ?: return null
        val live = row.liveType()
        val stores = (row.declaration as? KSClassDeclaration)?.takeIf { it.implements(Api.Stored) }
        val id = (if (live != null) live.id else stores?.typeId()) ?: return null
        val subscription = resolver.getClassDeclarationByName(resolver.getKSNameFromString("$stored.StoredSubscription")) ?: return null
        return Subscription.Stored(
            subscription,
            id,
            live,
        )
    }

    /** The subscription type of a subscribed event handler, as KSP found it. */
    private sealed interface Subscription {
        /** The subscription's own class. */
        val declaration: KSClassDeclaration

        /** The watched formula this is the lifecycle of, or null for any other subscription. */
        val watched: LiveType? get() = (this as? Stored)?.liveType?.takeIf { it.watched }

        /** The `HandlerSubscription` the plan carries. */
        fun plan(): CodeBlock

        /** Whether a value of this subscription is a [type], so a parameter of that type receives it. */
        fun isA(type: KSClassDeclaration): Boolean =
            declaration.qualifiedName?.asString() == type.qualifiedName?.asString() ||
                declaration.implements(type.toClassName())

        data class Stored(
            override val declaration: KSClassDeclaration,
            val typeId: String,
            val liveType: LiveType?,
        ) : Subscription {
            val live: Boolean get() = liveType != null

            override fun plan(): CodeBlock = CodeBlock.of("%T.Object(%T(%S))", Api.HandlerSubscription, declaration.toClassName(), typeId)
        }

        data class Object(
            override val declaration: KSClassDeclaration,
        ) : Subscription {
            override fun plan(): CodeBlock = CodeBlock.of("%T.Object(%T)", Api.HandlerSubscription, declaration.toClassName())
        }

        data class Entries(
            override val declaration: KSClassDeclaration,
        ) : Subscription {
            override fun plan(): CodeBlock = CodeBlock.of("%T.Entries(%T::class)", Api.HandlerSubscription, declaration.toClassName())
        }
    }

    /** Whether this receiver is a `SubscribedEvent` whose subscription is [type]. */
    context(resolver: Resolver)
    private fun KSType.isSubscribedBy(type: KSType): Boolean {
        val subscribed = resolver.getClassDeclarationByName(resolver.getKSNameFromString(Api.SubscribedEvent.canonicalName)) ?: return false
        if (declaration !is KSClassDeclaration) return false
        val argument = resolver.getTypeArgument(resolver.createKSTypeReferenceFromKSType(type.makeNotNullable()), Variance.INVARIANT)
        return subscribed.asType(listOf(argument)).isAssignableFrom(this)
    }

    /** The entry class of a `Triggered<X>` receiver: X, or X's bound when X is a type parameter. */
    private fun KSType.triggeredEntry(): KSClassDeclaration? {
        if (declaration.qualifiedName?.asString() != Api.Triggered.canonicalName) return null
        return arguments
            .singleOrNull()
            ?.type
            ?.resolve()
            ?.boundClass()
    }
}

/** Whether this class is an event: `Event` itself or any of its subtypes. */
internal fun KSClassDeclaration.isEvent(): Boolean = qualifiedName?.asString() == Api.Event.canonicalName || implements(Api.Event)

/** The class of this type, or the class bound of a type parameter. */
internal fun KSType.boundClass(): KSClassDeclaration? =
    when (val declaration = declaration) {
        is KSClassDeclaration -> {
            declaration
        }

        is KSTypeParameter -> {
            declaration.bounds
                .firstOrNull()
                ?.resolve()
                ?.boundClass()
        }

        is KSTypeAlias -> {
            declaration.type.resolve().boundClass()
        }

        else -> {
            null
        }
    }

/** This class with every type parameter star projected, so a generic class can be named without its arguments. */
internal fun KSClassDeclaration.starred(): TypeName {
    val name = toClassName()
    return if (typeParameters.isEmpty()) name else name.parameterizedBy(typeParameters.map { STAR })
}

/** This type with each type parameter replaced by its bound, so a generic handler can be called from a plain class. */
internal fun KSType.bounded(): TypeName = expanded().withBounds()

private fun KSType.withBounds(): TypeName {
    val name: TypeName =
        when (val declaration = declaration) {
            is KSTypeParameter -> {
                declaration.bounds
                    .firstOrNull()
                    ?.resolve()
                    ?.bounded() ?: ANY.copy(nullable = true)
            }

            is KSClassDeclaration -> {
                val raw = declaration.toClassName()
                if (arguments.isEmpty()) {
                    raw
                } else {
                    raw.parameterizedBy(
                        arguments.map { argument ->
                            val argumentType = argument.type?.resolve()
                            if (argument.variance == Variance.STAR || argumentType == null) {
                                STAR
                            } else {
                                val bounded = argumentType.bounded()
                                when (argument.variance) {
                                    Variance.COVARIANT -> WildcardTypeName.producerOf(bounded)
                                    Variance.CONTRAVARIANT -> WildcardTypeName.consumerOf(bounded)
                                    else -> bounded
                                }
                            }
                        },
                    )
                }
            }

            else -> {
                toTypeName()
            }
        }
    return name.copy(nullable = name.isNullable || isMarkedNullable)
}

private const val UNMATCHED = "A handler parameter must be a Candidate, Origin, Outcome, identity, subscription or trait interface."

private const val LIVE_WRITER_EVENT = "A live writer takes an event a source raises."

private val OCCURRENCE_INPUTS = setOf(Api.Candidate, Api.EventOrigin, Api.Outcome).map { it.canonicalName }

/** The input that says which player an entry runs for. */
private const val PROTAGONIST = "protagonist"

private const val ELAPSED = "com.typewritermc.stored.Elapsed"
private val storedCall = ClassName("com.typewritermc.stored", "StoredCall")
private val storedHandler = ClassName("com.typewritermc.events", "StoredHandler")

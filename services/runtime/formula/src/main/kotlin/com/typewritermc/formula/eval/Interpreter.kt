package com.typewritermc.formula.eval

import com.typewritermc.discovery.ReportedAnswer
import com.typewritermc.discovery.ReportedKey
import com.typewritermc.discovery.runExtension
import com.typewritermc.formula.FormulaCall
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.FormulaFailureException
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.NamedValue
import com.typewritermc.formula.NotProvided
import com.typewritermc.formula.RecordValue
import com.typewritermc.formula.check.Assign
import com.typewritermc.formula.check.Block
import com.typewritermc.formula.check.CheckedBinding
import com.typewritermc.formula.check.CheckedExpression
import com.typewritermc.formula.check.CheckedPattern
import com.typewritermc.formula.check.Compare
import com.typewritermc.formula.check.Constant
import com.typewritermc.formula.check.Construct
import com.typewritermc.formula.check.Drop
import com.typewritermc.formula.check.Elvis
import com.typewritermc.formula.check.Equals
import com.typewritermc.formula.check.EveryRow
import com.typewritermc.formula.check.EveryUse
import com.typewritermc.formula.check.ExpressionLine
import com.typewritermc.formula.check.FieldRead
import com.typewritermc.formula.check.FunctionCall
import com.typewritermc.formula.check.FunctionLine
import com.typewritermc.formula.check.FunctionReference
import com.typewritermc.formula.check.Guard
import com.typewritermc.formula.check.If
import com.typewritermc.formula.check.Invalid
import com.typewritermc.formula.check.Invoke
import com.typewritermc.formula.check.KeyLiteral
import com.typewritermc.formula.check.Lambda
import com.typewritermc.formula.check.LetLine
import com.typewritermc.formula.check.ListOf
import com.typewritermc.formula.check.LocalRead
import com.typewritermc.formula.check.Logic
import com.typewritermc.formula.check.Make
import com.typewritermc.formula.check.MapOf
import com.typewritermc.formula.check.Not
import com.typewritermc.formula.check.ResourceRead
import com.typewritermc.formula.check.SafeCast
import com.typewritermc.formula.check.ThingRead
import com.typewritermc.formula.check.TypeTest
import com.typewritermc.formula.check.When
import com.typewritermc.formula.check.nonNull
import com.typewritermc.formula.check.rowKey
import com.typewritermc.formula.check.rowThing
import com.typewritermc.formula.graph.DeepStacks
import com.typewritermc.formula.syntax.BinaryOperator
import com.typewritermc.identity.Engine
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.UsedBook
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.types.EvaluationValues
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.Ref
import com.typewritermc.types.Resource
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.apply
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.toValueAny
import skirout.editor.v1.type_catalog.FunctionTypeUse
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import java.util.IdentityHashMap
import java.util.concurrent.CancellationException
import kotlin.random.Random
import kotlin.time.Instant

/**
 * Evaluates this checked tree as the formula at [at], with [locals] bound: its context values and parameters. Never
 * throws for a failure of the formula itself; graph control flow and fatal JVM errors pass through.
 */
context(environment: EvaluationEnvironment)
fun CheckedExpression.evaluate(
    locals: Map<String, Any?>,
    at: ValueLocation,
    limits: EvaluationLimits = EvaluationLimits(),
): Evaluation<Any?> = Interpreter(environment, at, limits).outcome { evaluate(this@evaluate, locals) }

/** Evaluates this checked tree as [evaluate] does, and gives every local its top level knew where it ended. */
context(environment: EvaluationEnvironment)
internal fun CheckedExpression.evaluateLocals(
    locals: Map<String, Any?>,
    at: ValueLocation,
): Evaluation<Map<String, Any?>> =
    Interpreter(environment, at, EvaluationLimits()).outcome {
        val scope = HashMap(locals)
        if (this@evaluateLocals is Block) block(this@evaluateLocals, scope) else evaluate(this@evaluateLocals, scope)
        scope
    }

/** Calls this function value with [arguments], context first, as its own evaluation. */
context(environment: EvaluationEnvironment)
fun FunctionValue.call(
    arguments: List<Any?>,
    limits: EvaluationLimits = EvaluationLimits(),
): Evaluation<Any?> = Interpreter(environment, at, limits).outcome { enter(this@call, arguments) }

/** One evaluation: its depth and step counts, which every lambda a provider calls shares. */
private class Interpreter(
    private var environment: EvaluationEnvironment,
    private val at: ValueLocation,
    private val limits: EvaluationLimits,
) {
    private var depth = 0
    private var steps = 0

    fun <T> outcome(body: Interpreter.() -> T): Evaluation<T> =
        try {
            Evaluation.Value(body())
        } catch (failed: FailedEvaluation) {
            failed.origin ?: Evaluation.Failed(at, failed.reason)
        }

    fun evaluate(
        node: CheckedExpression,
        locals: Map<String, Any?>,
    ): Any? {
        step()
        return when (node) {
            is Constant -> {
                node.value
            }

            is LocalRead -> {
                environment.resolve(locals.getValue(node.name))
            }

            is ResourceRead -> {
                resourceRead(node, locals)
            }

            is FieldRead -> {
                fieldRead(node, locals)
            }

            is ThingRead -> {
                thingRead(node, locals)
            }

            is FunctionCall -> {
                functionCall(node, locals)
            }

            is FunctionReference -> {
                reference(node)
            }

            is Invoke -> {
                invoke(node, locals)
            }

            is Construct -> {
                construct(node, locals)
            }

            else -> {
                every(node, locals)
            }
        }
    }

    /** A node that lists everything of one kind there is. */
    private fun every(
        node: CheckedExpression,
        locals: Map<String, Any?>,
    ): Any? =
        when (node) {
            is EveryRow -> everyRow(node, locals)
            is EveryUse -> environment.everyUse(node.book, node.from)
            else -> control(node, locals)
        }

    /** A node that picks which of its parts run: a branch, a match, a comparison or a logical operator. */
    private fun control(
        node: CheckedExpression,
        locals: Map<String, Any?>,
    ): Any? =
        when (node) {
            is If -> branch(node, locals)
            is When -> choose(node, locals)
            is Equals -> equals(node, locals)
            is Compare -> compare(evaluate(node.comparison, locals) as Int, node.operator)
            is Logic -> logic(node, locals)
            is Not -> !(evaluate(node.value, locals) as Boolean)
            is Elvis -> elvis(node, locals)
            else -> statement(node, locals)
        }

    private fun statement(
        node: CheckedExpression,
        locals: Map<String, Any?>,
    ): Any? =
        when (node) {
            is Assign -> {
                assign(node, locals)
            }

            is Guard -> {
                (environment as ChangeEnvironment).guard(evaluate(node.condition, locals) as Boolean) {
                    node.message?.let { evaluate(it, locals) as String }
                }
            }

            is Make -> {
                make(node, locals)
            }

            is Drop -> {
                evaluate(node.target, locals)?.let { (environment as ChangeEnvironment).drop(node.variable, it) }
            }

            is Lambda -> {
                lambda(node, locals)
            }

            is Block -> {
                block(node, HashMap(locals))
            }

            else -> {
                shape(node, locals)
            }
        }

    /** A node that tests or builds a value's shape: a type test, a cast, a collection, a value written out, or a part that did not check. */
    private fun shape(
        node: CheckedExpression,
        locals: Map<String, Any?>,
    ): Any? =
        when (node) {
            is TypeTest -> environment.isA(evaluate(node.value, locals), node.tested) != node.negated
            is SafeCast -> safeCast(node, locals)
            is ListOf -> listValue(node, locals)
            is MapOf -> mapValue(node, locals)
            is KeyLiteral -> boundary { environment.binding(node.type).toValueAny(node.value, environment) }
            is Invalid -> throw FailedEvaluation(FormulaFailure.Dependency(at.resource))
            else -> error("Every checked node has an evaluation; ${node::class.simpleName} has none.")
        }

    private fun elvis(
        node: Elvis,
        locals: Map<String, Any?>,
    ): Any? = evaluate(node.left, locals) ?: evaluate(node.right, locals)

    // A part that did not check with no problem of its own, such as an emptied reference or a gone type, has its
    // finding at that source, so reaching it fails silently with Dependency.

    // Each node with more than one step has its own function, so the frame of evaluate, which every nested call
    // passes through, stays small and the depth limit fits in a small stack.

    private fun lambda(
        node: Lambda,
        locals: Map<String, Any?>,
    ): FunctionValue = FunctionValue(node.body, node.contextBindings() + node.parameters, locals.toMap(), at, path = environment.path)

    private fun equals(
        node: Equals,
        locals: Map<String, Any?>,
    ): Boolean =
        formulaEquals(environment.force(evaluate(node.left, locals)), environment.force(evaluate(node.right, locals))) != node.negated

    private fun safeCast(
        node: SafeCast,
        locals: Map<String, Any?>,
    ): Any? {
        val value = evaluate(node.value, locals)
        return if (environment.isA(value, node.tested)) value else null
    }

    private fun listValue(
        node: ListOf,
        locals: Map<String, Any?>,
    ): List<Any?> = node.items.map { evaluate(it, locals) }

    private fun mapValue(
        node: MapOf,
        locals: Map<String, Any?>,
    ): Map<Any?, Any?> {
        val entries = LinkedHashMap<FormulaKey, Any?>()
        node.entries.forEach { (key, value) -> entries[FormulaKey(environment.force(evaluate(key, locals)))] = evaluate(value, locals) }
        return entries.entries.associateTo(LinkedHashMap()) { (key, value) -> key.value to value }
    }

    /**
     * A user function call. The first one off the large stacks moves onto one, and every [CALLS_PER_STACK] nested calls
     * continue on a fresh one, so the depth limit is reachable from any caller, however little stack it has left.
     */
    fun enter(
        function: FunctionValue,
        arguments: List<Any?>,
    ): Any? {
        depth++
        try {
            if (depth > limits.maxDepth) throw FailedEvaluation(FormulaFailure.RecursionLimit)
            return if (depth % CALLS_PER_STACK != 0 &&
                DeepStacks.isCurrent()
            ) {
                body(function, arguments)
            } else {
                DeepStacks.run { body(function, arguments) }
            }
        } finally {
            depth--
        }
    }

    private fun body(
        function: FunctionValue,
        arguments: List<Any?>,
    ): Any? {
        val locals = HashMap(function.captured)
        function.self?.let { locals[it] = function }
        function.parameters.zip(arguments).forEach { (parameter, argument) -> bind(parameter, argument, locals) }
        val caller = environment
        if (function.path == caller.path) return evaluate(function.tree, locals)
        environment = caller.at(function.path)
        try {
            // What comes out is read here, so nothing in it can still wait for the copy it is from.
            return environment.force(evaluate(function.tree, locals))
        } finally {
            environment = caller
        }
    }

    private fun resourceRead(
        node: ResourceRead,
        locals: Map<String, Any?>,
    ): Any? {
        val keys = keysOf(node, locals)
        if (node.safe && keys.containsValue(null)) return null
        val use = node.use ?: return environment.resolve(environment.exported(node.id, keys, node.asked))
        val there = environment.at(pathOf(use, locals) ?: return nullTarget(node.safe))
        // What comes out is read here, so nothing in it can still wait for the copy it is from.
        return there.force(there.exported(node.id, keys, node.asked))
    }

    /** The path of the copies that the use [node] gives makes, or null when it gives none. */
    private fun pathOf(
        node: CheckedExpression,
        locals: Map<String, Any?>,
    ): InstancePath? {
        val use = environment.force(evaluate(node, locals)) ?: return null

        @Suppress("UNCHECKED_CAST")
        val binding = environment.binding(node.type.nonNull()) as NativeBinding<Any>
        return (binding.fromValueAny(use, environment) as UsedBook<*>).path
    }

    private fun keysOf(
        node: ResourceRead,
        locals: Map<String, Any?>,
    ): Map<String, Any?> =
        if (node.keys.isEmpty()) {
            emptyMap()
        } else {
            node.keys.mapValues { (_, key) ->
                environment.force(evaluate(key, locals))
            }
        }

    private fun fieldRead(
        node: FieldRead,
        locals: Map<String, Any?>,
    ): Any? {
        val target = evaluate(node.target, locals) ?: return nullTarget(node.safe)
        return readField(target, node.field)
    }

    private fun thingRead(
        node: ThingRead,
        locals: Map<String, Any?>,
    ): Any? {
        val thing = evaluate(node.target, locals) ?: return nullTarget(node.safe)
        return environment.resolve(environment.partOf(node.variable, thing, node.name, node.asked))
    }

    /**
     * The rows of [node], which are asked for before the filter runs that asks for less. When what it compares with fails, it is
     * given every row, and fails itself only if it gets to that. An answer that is not there yet is no failure.
     */
    private fun everyRow(
        node: EveryRow,
        locals: Map<String, Any?>,
    ): List<Any?> =
        try {
            askedRows(node, locals)
        } catch (failed: FailedEvaluation) {
            if (node.parts.isEmpty()) throw failed
            environment.everyRow(node.variable, emptyMap(), null)
        }

    /** No row holds null, so one that is asked for by a null is not there. */
    private fun askedRows(
        node: EveryRow,
        locals: Map<String, Any?>,
    ): List<Any?> {
        val keys = node.keys.mapValues { (_, key) -> environment.force(evaluate(key, locals)) }
        val value = node.value?.let { environment.force(evaluate(it, locals)) }
        if (keys.containsValue(null) || (node.value != null && value == null)) return emptyList()
        return environment.everyRow(node.variable, keys, value)
    }

    private fun make(
        node: Make,
        locals: Map<String, Any?>,
    ): Any? {
        val keys = node.keys.mapValues { (_, key) -> environment.force(evaluate(key, locals)) }
        if (node.safe && keys.containsValue(null)) return null
        val fields = node.fields.mapValues { (_, field) -> environment.force(evaluate(field, locals)) }
        val origin = ValueLocation.serializer.toJsonCode(at) + node.span.start
        return environment.resolve((environment as ChangeEnvironment).make(node.variable, keys, fields, origin))
    }

    private fun assign(
        node: Assign,
        locals: Map<String, Any?>,
    ) {
        val changes = environment as ChangeEnvironment
        when (val target = node.target) {
            is ResourceRead -> {
                val keys = keysOf(target, locals)
                val within = locals + keys.mapKeys { (key, _) -> rowKey(key) }
                val there =
                    target.use?.let { use ->
                        changes.at(checkNotNull(pathOf(use, locals)) { "The checker allows a change only in a use that is there." })
                    } ?: changes
                there.assign(target.id, keys, node.onlyIfAbsent) { evaluate(node.value, within) }
            }

            is ThingRead -> {
                val thing = checkNotNull(evaluate(target.target, locals)) { "The checker allows a change only of a thing that is there." }
                changes.assign(target.variable, thing, target.name, node.onlyIfAbsent) {
                    evaluate(node.value, locals + (rowThing to thing))
                }
            }

            else -> {
                error("The checker allows a change only of a variable.")
            }
        }
    }

    private fun nullTarget(safe: Boolean): Any? =
        if (safe) null else error("The checker allows a plain field read only on a value that is not null.")

    /** Field [field] of [target], resolved one level: a record's field, a value class's value, or the field of the resource a Ref names. */
    private fun readField(
        target: Any,
        field: String,
    ): Any? =
        environment.resolve(
            when (target) {
                is RecordValue -> target.fields[field]
                is NamedValue -> target.value
                is Ref<*, *> -> environment.fieldOf(target.target, field)
                else -> error("A field read on ${target::class.simpleName}.")
            },
        )

    private fun functionCall(
        node: FunctionCall,
        locals: Map<String, Any?>,
    ): Any? {
        val arguments = ArrayList<Any?>(node.arguments.size)
        for ((index, argument) in node.arguments.withIndex()) {
            val value = if (argument == null) NotProvided else evaluate(argument, locals)
            if (index == 0 && node.safe && value == null) return null
            arguments += value
        }
        return call(node.function, node.typeArguments, arguments)
    }

    /**
     * The failure rule. A provider calling a lambda re-enters the interpreter through this boundary, so inner failures
     * and graph control flow pass through unchanged; only what the provider itself threw becomes its failure. A
     * collection it returns costs one step per item.
     *
     * A provider that takes a lambda runs on a large stack itself, since each call of the lambda needs one: otherwise
     * every item of a list would cost a switch to another thread and back.
     */
    private fun call(
        function: FormulaFunction,
        solved: Map<ParameterKey, TypeUse>,
        arguments: List<Any?>,
    ): Any? {
        step()
        val provider = ProviderCall(function, solved)
        val result =
            boundary {
                if (DeepStacks.isCurrent() || arguments.none { it is FunctionValue }) {
                    provider.run(arguments)
                } else {
                    DeepStacks.run { provider.run(arguments) }
                }
            }
        when (result) {
            is Collection<*> -> charge(result.size)
            is Map<*, *> -> charge(result.size)
        }
        return result
    }

    /** A formula function used as a value: a function value whose body calls it with its own parameters. */
    private fun reference(node: FunctionReference): FunctionValue {
        val type = (node.type as TypeUse.FunctionWrapper).value
        val slots = type.context + type.parameters
        val names = slots.indices.map { "\$$it" }
        val signature = node.function.signature
        val arguments =
            (0 until signature.context.size + signature.parameters.size).map { index ->
                slots.getOrNull(index)?.let { LocalRead(names[index], it.type, node.span) }
            }
        val tree = FunctionCall(node.function, node.typeArguments, arguments, false, type.result, node.span)
        return FunctionValue(
            tree,
            slots.mapIndexed {
                index,
                slot,
                ->
                CheckedBinding.Named(names[index], slot.type)
            },
            emptyMap(),
            at,
            path = environment.path,
        )
    }

    private fun invoke(
        node: Invoke,
        locals: Map<String, Any?>,
    ): Any? {
        val function = evaluate(node.function, locals) ?: return nullTarget(node.safe)
        val arguments = node.arguments.map { evaluate(it, locals) }
        if (node.safe && node.isDotted && arguments.first() == null) return null
        return enter(function as FunctionValue, arguments)
    }

    private fun construct(
        node: Construct,
        locals: Map<String, Any?>,
    ): Any? {
        val fields = node.fields.mapValues { (_, value) -> evaluate(value, locals) }
        return boundary { environment.construct(node.type, fields) }
    }

    /** Runs [node] with what is in [scope], which each of its lines adds to. */
    fun block(
        node: Block,
        scope: HashMap<String, Any?>,
    ): Any? {
        for (line in node.lines) {
            when (line) {
                is LetLine -> {
                    val value = evaluate(line.value, scope)
                    if (value == null && line.otherwise != null) return evaluate(line.otherwise, scope)
                    bind(line.binding, value, scope)
                }

                is FunctionLine -> {
                    val function = line.function
                    scope[line.name] =
                        FunctionValue(
                            function.body,
                            function.contextBindings() + function.parameters,
                            scope.toMap(),
                            at,
                            line.name,
                            environment.path,
                        )
                }

                is ExpressionLine -> {
                    evaluate(line.value, scope)
                }
            }
        }
        return evaluate(node.result, scope)
    }

    private fun branch(
        node: If,
        locals: Map<String, Any?>,
    ): Any? {
        val binding =
            node.binding ?: return evaluate(if (evaluate(node.condition, locals) as Boolean) node.then else node.otherwise, locals)
        val value = evaluate(node.condition, locals) ?: return evaluate(node.otherwise, locals)
        val scope = HashMap(locals)
        bind(binding, value, scope)
        return evaluate(node.then, scope)
    }

    private fun choose(
        node: When,
        locals: Map<String, Any?>,
    ): Any? {
        val subject = node.subject?.let { evaluate(it, locals) }
        val scope = HashMap(locals)
        node.subjectName?.let { scope[it] = subject }
        for (arm in node.arms) {
            for (pattern in arm.patterns) {
                val armScope = HashMap(scope)
                if (matches(pattern, subject, armScope) && (arm.guard == null || evaluate(arm.guard, armScope) as Boolean)) {
                    return evaluate(arm.body, armScope)
                }
            }
        }
        error("The checker proves every when exhaustive.")
    }

    private fun matches(
        pattern: CheckedPattern,
        subject: Any?,
        scope: HashMap<String, Any?>,
    ): Boolean =
        when (pattern) {
            is CheckedPattern.Is -> {
                environment.isA(subject, pattern.type).also { matched ->
                    if (matched) {
                        pattern.bindings.forEach { (field, binding) -> bind(binding, readField(subject!!, field), scope) }
                        pattern.narrowed?.let { scope[it] = subject }
                    }
                }
            }

            is CheckedPattern.Test -> {
                evaluate(pattern.condition, scope) as Boolean
            }

            CheckedPattern.Else -> {
                true
            }
        }

    private fun logic(
        node: Logic,
        locals: Map<String, Any?>,
    ): Boolean =
        when (node.operator) {
            BinaryOperator.And -> evaluate(node.left, locals) as Boolean && evaluate(node.right, locals) as Boolean
            BinaryOperator.Or -> evaluate(node.left, locals) as Boolean || evaluate(node.right, locals) as Boolean
            else -> error("${node.operator} is not a logic operator.")
        }

    private fun compare(
        answer: Int,
        operator: BinaryOperator,
    ): Boolean =
        when (operator) {
            BinaryOperator.Less -> answer < 0
            BinaryOperator.LessOrEqual -> answer <= 0
            BinaryOperator.Greater -> answer > 0
            BinaryOperator.GreaterOrEqual -> answer >= 0
            else -> error("$operator is not a comparison.")
        }

    private fun bind(
        binding: CheckedBinding,
        value: Any?,
        scope: MutableMap<String, Any?>,
    ) {
        when (binding) {
            is CheckedBinding.Named -> scope[binding.name] = value
            is CheckedBinding.Fields -> binding.fields.forEach { (field, inner) -> bind(inner, readField(value!!, field), scope) }
            CheckedBinding.Ignored -> Unit
        }
    }

    private fun step() {
        if (++steps > limits.maxSteps) throw FailedEvaluation(FormulaFailure.StepLimit)
        if (steps % CANCEL_CHECK_INTERVAL == 0) environment.ensureCurrent()
    }

    private fun charge(count: Int) {
        val before = steps
        steps += count
        if (steps > limits.maxSteps) throw FailedEvaluation(FormulaFailure.StepLimit)
        if (before / CANCEL_CHECK_INTERVAL != steps / CANCEL_CHECK_INTERVAL) environment.ensureCurrent()
    }

    /**
     * One call of a formula function. It owns the crossing a generated provider uses at its own edge, the first failure
     * or graph signal a lambda raised, and how long its lambdas stay valid. Graph control is a CancellationException,
     * and a value still loading is an ordinary exception, so a provider could swallow either; the kept signal is rethrown
     * whatever the provider did.
     */
    private inner class ProviderCall(
        private val function: FormulaFunction,
        private val solved: Map<ParameterKey, TypeUse>,
    ) : FormulaCall,
        EvaluationValues by environment {
        private var signal: Throwable? = null
        private var open = true
        private val lambdas = IdentityHashMap<Function<*>, FunctionValue>()

        fun run(arguments: List<Any?>): Any? {
            val outcome = runCatching { function.invoke(this, arguments) }
            open = false
            signal?.let { throw it }
            return outcome.getOrThrow()
        }

        /** The checker solves every type argument of a call, so the declared template applies once and every position converts at its concrete type. */
        override fun intoKotlin(
            value: Any?,
            type: TypeTemplate,
        ): Any? = keeping { into(value, type.concrete()) }

        override fun fromKotlin(
            value: Any?,
            type: TypeTemplate,
        ): Any? = from(value, type.concrete())

        override fun display(value: Any?): String = environment.display(value)

        override fun <R : Resource> identityOf(ref: Ref<*, R>): ResourceIdentity<R> =
            ResourceIdentity(ref.target, keeping { environment.pathOf(ref.target) })

        override fun <T : Live> live(key: LiveKey<T>): LiveAnswer<T> = keeping { environment.live(key) }

        override fun <T : Live> liveAll(declaration: String): List<T> = keeping { environment.liveAll(declaration) }

        override fun fact(
            about: ReportedKey,
            value: Any,
            engine: Engine,
        ): ReportedAnswer? = keeping { environment.fact(about, value, engine) }

        override val now: Instant get() = keeping { environment.now }

        /** Runs [read] for the provider and keeps what no provider may answer for: an inner failure, control flow, or no answer yet. */
        private inline fun <T> keeping(read: () -> T): T =
            runCatching(read)
                .onFailure { raised ->
                    if (raised is FailedEvaluation || raised is CancellationException || raised is NoAnswerYet) signal = signal ?: raised
                }.getOrThrow()

        override val random: Random get() = environment.random

        override val remainingSteps: Int get() = limits.maxSteps - steps

        private fun TypeTemplate.concrete(): TypeUse =
            when (val applied = apply(solved)) {
                is Resolution.Ready -> applied.value
                is Resolution.Invalid -> error("The checker left a type argument of ${function.name} unsolved.")
            }

        /** [given] at [type] for Kotlin. A stored Var anywhere inside it is worked out here, as a Var field is when read. */
        private fun into(
            given: Any?,
            type: TypeUse,
        ): Any? {
            if (given === NotProvided) return given
            val value = environment.resolve(given) ?: return null
            val collection = (type as? TypeUse.NamedWrapper)?.value
            return when {
                type is TypeUse.NullableWrapper -> {
                    into(value, type.value.value)
                }

                type is TypeUse.FunctionWrapper -> {
                    kotlinFunction(value as FunctionValue, type.value)
                }

                collection?.definition == StandardTypes.set -> {
                    (value as Set<*>).mapTo(LinkedHashSet()) { into(it, collection.arguments[0]) }
                }

                collection?.definition == StandardTypes.list -> {
                    (value as List<*>).map { into(it, collection.arguments[0]) }
                }

                collection?.definition == StandardTypes.map -> {
                    (value as Map<*, *>).entries.associateTo(LinkedHashMap()) { (key, item) ->
                        into(key, collection.arguments[0]) to into(item, collection.arguments[1])
                    }
                }

                else -> {
                    environment.binding(type).fromValueAny(value, this)
                }
            }
        }

        private fun from(
            value: Any?,
            type: TypeUse,
        ): Any? {
            if (value == null) return null
            val collection = (type as? TypeUse.NamedWrapper)?.value
            return when {
                type is TypeUse.NullableWrapper -> {
                    from(value, type.value.value)
                }

                type is TypeUse.FunctionWrapper -> {
                    lambdas[value] ?: fail("A provider returned a function it was not given.")
                }

                collection?.definition == StandardTypes.set -> {
                    (value as Set<*>).mapTo(LinkedHashSet()) { from(it, collection.arguments[0]) }
                }

                collection?.definition == StandardTypes.list -> {
                    (value as List<*>).map { from(it, collection.arguments[0]) }
                }

                collection?.definition == StandardTypes.map -> {
                    (value as Map<*, *>).entries.associateTo(LinkedHashMap()) { (key, item) ->
                        from(key, collection.arguments[0]) to from(item, collection.arguments[1])
                    }
                }

                else -> {
                    environment.binding(type).toValueAny(value, this)
                }
            }
        }

        private fun kotlinFunction(
            lambda: FunctionValue,
            type: FunctionTypeUse,
        ): Function<*> {
            val slots = type.context + type.parameters

            fun calling(arguments: List<Any?>): Any? {
                check(open) { "A provider kept a formula lambda past its call." }
                return keeping {
                    into(
                        enter(lambda, arguments.zip(slots) { argument, slot -> from(argument, slot.type) }),
                        type.result,
                    )
                }
            }
            val none: () -> Any? = { calling(emptyList()) }
            val one: (Any?) -> Any? = { a -> calling(listOf(a)) }
            val two: (Any?, Any?) -> Any? = { a, b -> calling(listOf(a, b)) }
            val three: (Any?, Any?, Any?) -> Any? = { a, b, c -> calling(listOf(a, b, c)) }
            val kotlin: Function<*> =
                when (slots.size) {
                    0 -> none
                    1 -> one
                    2 -> two
                    3 -> three
                    else -> error("A provider function parameter takes at most three values.")
                }
            return kotlin.also { lambdas[it] = lambda }
        }
    }
}

/** The context of a lambda's function type, bound by name before its parameters, as a call passes context first. */
private fun Lambda.contextBindings(): List<CheckedBinding> =
    (type as? TypeUse.FunctionWrapper)
        ?.value
        ?.context
        .orEmpty()
        .map { CheckedBinding.Named(it.name, it.type) }

/**
 * Turns what a provider or constructor threw into the evaluation's failure. An inner failure and a read without an
 * answer yet pass unchanged;
 * cancellation, graph control and fatal JVM errors pass through, while a provider's own LinkageError or stack overflow
 * is its failure.
 */
private inline fun <T> boundary(body: () -> T): T =
    runExtension(body) { failure ->
        if (failure is FailedEvaluation || failure is NoAnswerYet) throw failure
        throw FailedEvaluation(extensionFailure(failure), failure)
    }

/** The evaluation's failure for what a provider or constructor threw. */
private fun extensionFailure(failure: Throwable): FormulaFailure =
    when (failure) {
        is FormulaFailureException -> failure.reason
        is ArithmeticException -> arithmeticFailure(failure)
        else -> FormulaFailure.ProviderThrew(failure.message ?: failure::class.simpleName.orEmpty())
    }

/** Exact arithmetic throws one exception type for both cases; its message tells them apart. */
private fun arithmeticFailure(failure: ArithmeticException): FormulaFailure {
    val message = failure.message.orEmpty().lowercase()
    return if ("zero" in message || "undefined" in message) FormulaFailure.DivisionByZero else FormulaFailure.Overflow
}

private const val CALLS_PER_STACK = 64

private const val CANCEL_CHECK_INTERVAL = 1024

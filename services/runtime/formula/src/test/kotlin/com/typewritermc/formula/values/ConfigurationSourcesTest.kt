package com.typewritermc.formula.values

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.configurations.ConfigurationScopeRealmDefinition
import com.typewritermc.configurations.ConfigurationScopeTargetedDefinition
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.ConfigurationSets
import com.typewritermc.configurations.ConfigurationTargets
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.formula.VarComputedDefinition
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.FunctionValue
import com.typewritermc.formula.eval.call
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.testing.BoxDefinition
import com.typewritermc.formula.testing.Chained
import com.typewritermc.formula.testing.ChainedDefinition
import com.typewritermc.formula.testing.PrizesDefinition
import com.typewritermc.formula.testing.RecordSource
import com.typewritermc.formula.testing.Reward
import com.typewritermc.formula.testing.RewardDefinition
import com.typewritermc.formula.testing.RewardStyle
import com.typewritermc.formula.testing.RewardStyleDefinition
import com.typewritermc.formula.testing.ScoringDefinition
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.read
import com.typewritermc.formula.testing.smithUse
import com.typewritermc.formula.testing.sourceRecord
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.field
import com.typewritermc.types.functionUse
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.setValue
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.DeclarationOwner
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

val ConfigurationSourcesTest by testSuite {
    test("a nested patch uses the inner record default for an omitted sibling") {
        val reward = RewardDefinition.id.use()
        with(ConfigurationWorld(PrizesDefinition.id.use())) {
            val gold = requireNotNull(sourceRecord(reward, Reward(8)).field("gold"))
            val patch = DataValue.named(StandardTypes.Patch.id.namedUse(listOf(reward)), DataValue.record("gold" to gold))
            change(realm, layer(global, "prize" to patch))
            val sources = ConfigurationSources(section, style, a)
            val slot = DeclarationOwner.partial(localIdentity = "box")
            graph.read(ConfigurationProblems(sources, slot)) shouldBe emptyList()
            val cursor = ConfigurationCursor(sources, slot, ValuePath.root.field("prize").field("chest"))
            graph.read(EvaluateConfiguration(cursor)) shouldBe Evaluation.Value(false)
            change(section, order())
            graph.read(ConfigurationProblems(sources, slot)).map { it.field } shouldBe listOf("prize.gold")
            graph.read(EvaluateConfiguration(cursor)) shouldBe Evaluation.Value(false)
        }
    }

    test("publication follows only formulas that read inherited and tracks a retargeted tail") {
        val score = functionUse(parameters = listOf("level" to int), result = int)
        with(ConfigurationWorld(BoxDefinition.id.use(listOf(score)))) {
            val check =
                ConfigurationProblems(ConfigurationSources(section, style, a), DeclarationOwner.partial(localIdentity = "score"))
            val scope = requireNotNull(targets(book).field("scope"))
            change(r, layer(scope, "x" to functionBody("inherited(level)")))
            graph.read(check).map { it.field } shouldBe listOf("x")
            change(realm, layer(global, "x" to functionBody("level * 2")))
            graph.read(check) shouldBe emptyList()
            change(realm, layer(requireNotNull(targets(b).field("scope")), "x" to functionBody("level * 2")))
            graph.read(check).map { it.field } shouldBe listOf("x")
            change(r, layer(scope, "x" to functionBody("level")))
            graph.read(check) shouldBe emptyList()
        }
    }

    test("a contribution computing a whole record supplies the requested child") {
        with(ConfigurationWorld(RewardStyleDefinition.id.use())) {
            val value = sourceRecord(style, RewardStyle(Var.Computed(Formula("reward(7)"))))
            change(realm, layer(global, "reward" to requireNotNull(value.field("reward"))))
            val path = ValuePath.root.field("reward")
            val cursor =
                ConfigurationCursor(
                    ConfigurationSources(section, style, a),
                    DeclarationOwner.partial(localIdentity = "style"),
                    path.field("gold"),
                )
            graph.read(EvaluateConfiguration(cursor)) shouldBe Evaluation.Value(7)
        }
    }

    test("a plain value with a computed part overrides the sources below it, and its part has no inherited of its own") {
        with(ConfigurationWorld(RewardStyleDefinition.id.use())) {
            val reward = RewardDefinition.id.use()

            fun mixed(gold: String): DataValue {
                val computed = VarComputedDefinition.id.namedUse(listOf(int, functionUse(result = int)))
                val fields =
                    DataValue.record(
                        "gold" to DataValue.named(computed, DataValue.record("formula" to functionBody(gold))),
                        "chest" to DataValue.BooleanWrapper(false),
                    )
                return DataValue.named(
                    VarValueDefinition.id.namedUse(listOf(reward, functionUse(result = reward))),
                    DataValue.record("value" to DataValue.named(RewardDefinition.id.namedUse(), fields)),
                )
            }
            val scope = requireNotNull(targets(book).field("scope"))
            val lower = sourceRecord(style, RewardStyle(Var.Value(Reward(9))))
            change(realm, layer(global, "reward" to requireNotNull(lower.field("reward"))))
            val cursor =
                ConfigurationCursor(
                    ConfigurationSources(section, style, a),
                    DeclarationOwner.partial(localIdentity = "style"),
                    ValuePath.root.field("reward").field("gold"),
                )
            graph.read(EvaluateConfiguration(cursor)) shouldBe Evaluation.Value(9)
            change(r, layer(scope, "reward" to mixed("3 + 4")))
            graph.read(EvaluateConfiguration(cursor)) shouldBe Evaluation.Value(7)
            change(r, layer(scope, "reward" to mixed("inherited + 1")))
            (graph.read(EvaluateConfiguration(cursor)) as Evaluation.Failed).at shouldBe
                ValueLocation
                    .of(r)
                    .field("values")
                    .field("reward")
                    .field("value")
                    .field("gold")
        }
    }

    test("a formula independent of inherited remains evaluable at its own location") {
        with(ConfigurationWorld(RewardStyleDefinition.id.use())) {
            val value = sourceRecord(style, RewardStyle(Var.Computed(Formula("reward(7)"))))
            change(realm, layer(global, "reward" to requireNotNull(value.field("reward"))))
            val at = ValueLocation.of(realm).field("values").field("reward")
            val result = graph.read(Evaluate(at)) as Evaluation.Value
            (result.value as com.typewritermc.formula.RecordValue).fields["gold"] shouldBe 7
        }
    }

    test("an inherited function captures context without shifting explicit arguments") {
        val score = functionUse(context = listOf("base" to int), parameters = listOf("level" to int), result = int)
        with(ConfigurationWorld(BoxDefinition.id.use(listOf(score)))) {
            change(r, layer(requireNotNull(targets(book).field("scope")), "x" to functionBody("inherited(level + 1)")))
            change(realm, layer(global, "x" to functionBody("base * level")))
            val cursor =
                ConfigurationCursor(
                    ConfigurationSources(section, style, a),
                    DeclarationOwner.partial(localIdentity = "score"),
                    ValuePath.root.field("x"),
                )
            val result = graph.read(EvaluateConfiguration(cursor, mapOf("base" to 10))) as Evaluation.Value
            val function = result.value as FunctionValue
            with(SourceEvaluationEnvironment(graph.pin(GraphWork()))) { function.call(listOf(3)) } shouldBe Evaluation.Value(40)
        }
    }

    test("an inherited function reads its tail in the calling revision") {
        with(ConfigurationWorld(ScoringDefinition.id.use())) {
            val score = functionUse(parameters = listOf("level" to int), result = int)
            val actual = VarValueDefinition.id.namedUse(listOf(score, functionUse(result = score)))

            fun body(text: String): DataValue {
                val formula = functionBody(text)
                return DataValue.named(actual, DataValue.record("value" to formula))
            }
            change(r, layer(requireNotNull(targets(book).field("scope")), "score" to body("inherited(level + 1)")))
            change(realm, layer(global, "score" to body("level * 2")))
            val cursor =
                ConfigurationCursor(
                    ConfigurationSources(section, style, a),
                    DeclarationOwner.partial(localIdentity = "score"),
                    ValuePath.root.field("score"),
                )
            val result = graph.read(EvaluateConfiguration(cursor)) as Evaluation.Value
            val function = result.value as FunctionValue

            fun invoke() = with(SourceEvaluationEnvironment(graph.pin(GraphWork()))) { function.call(listOf(3)) }
            invoke() shouldBe Evaluation.Value(8)
            change(realm, layer(global, "score" to body("level * 3")))
            invoke() shouldBe Evaluation.Value(12)
        }
    }

    test("a missing catalog fallback belongs to the applied style across subjects") {
        with(ConfigurationWorld(RewardDefinition.id.use())) {
            change(realm, layer(global))

            fun missing(subject: ResourceId): Evaluation.Failed {
                val cursor =
                    ConfigurationCursor(
                        ConfigurationSources(section, style, subject),
                        DeclarationOwner.partial(localIdentity = "reward"),
                        ValuePath.root.field("gold"),
                    )
                return graph.read(EvaluateConfiguration(cursor)) as Evaluation.Failed
            }
            val failure = missing(a)
            failure shouldBe missing(b)
            failure.at.resource shouldBe section
            failure.defaultsOf shouldBe RewardDefinition.id.namedUse()
        }
    }

    test("the tail uses the checked fallback and an unfinished override masks it") {
        with(ConfigurationWorld(RewardDefinition.id.use())) {
            change(realm, layer(global))
            val field = ValuePath.root.field("chest")
            val cursor =
                ConfigurationCursor(ConfigurationSources(section, style, a), DeclarationOwner.partial(localIdentity = "reward"), field)
            graph.read(EvaluateConfiguration(cursor)) shouldBe Evaluation.Value(false)
            change(realm, layer(global, "chest" to DataValue.UNFILLED))
            val at = ValueLocation.of(realm).field("values").field("chest")
            graph.read(EvaluateConfiguration(cursor)) shouldBe
                Evaluation.Failed(
                    at,
                    com.typewritermc.formula.FormulaFailure
                        .Unfilled(at),
                )
            graph.read(EvaluateConfiguration(requireNotNull(graph.read(cursor)).inherited)) shouldBe Evaluation.Value(false)
        }
    }

    test("inherited follows the remaining sources for this subject and context") {
        val style = ChainedDefinition.id.use()
        with(ConfigurationWorld(style)) {
            fun supplied(
                scope: DataValue,
                expression: String,
            ): AuthoringRecord {
                val value = sourceRecord(style, Chained(Var.Computed(Formula(expression))))
                return layer(scope, "chained" to requireNotNull(value.field("chained")))
            }
            val scopeR = requireNotNull(targets(book).field("scope"))
            val scopeS = requireNotNull(targets(book, a).field("scope"))
            change(r, supplied(scopeR, "inherited + 2"))
            change(s, supplied(scopeS, "inherited * 3"))
            change(realm, supplied(global, "chain"))

            fun result(
                subject: ResourceId,
                chain: Int,
            ): Evaluation<Any?> {
                val cursor =
                    ConfigurationCursor(
                        ConfigurationSources(section, style, subject),
                        DeclarationOwner.partial(localIdentity = "entry"),
                        ValuePath.root.field("chained"),
                    )
                return graph.read(EvaluateConfiguration(cursor, mapOf("chain" to chain)))
            }
            result(a, 4) shouldBe Evaluation.Value(18)
            result(b, 4) shouldBe Evaluation.Value(14)
            result(a, 7) shouldBe Evaluation.Value(27)
            change(realm, layer(global, "chained" to DataValue.UNFILLED))
            change(s, supplied(scopeS, "if (chain > 0) 10 else inherited"))
            result(a, 4) shouldBe Evaluation.Value(10)
            result(b, 4) shouldBe Evaluation.Value(12)
            val at = ValueLocation.of(realm).field("values").field("chained")
            result(b, 0) shouldBe
                Evaluation.Failed(
                    at,
                    com.typewritermc.formula.FormulaFailure
                        .Unfilled(at),
                )
        }
    }

    test("a setting that reads the clock needs a time, through inherited and through a function too") {
        val time = kotlin.time.Instant.fromEpochSeconds(60)
        val style = ChainedDefinition.id.use()
        with(ConfigurationWorld(style)) {
            fun supplied(
                scope: DataValue,
                expression: String,
            ) = layer(
                scope,
                "chained" to requireNotNull(sourceRecord(style, Chained(Var.Computed(Formula(expression)))).field("chained")),
            )
            change(r, supplied(requireNotNull(targets(book).field("scope")), "inherited + 2"))
            change(realm, supplied(global, "if (now >= now) 40 else 0"))
            val cursor =
                ConfigurationCursor(
                    ConfigurationSources(section, style, a),
                    DeclarationOwner.partial(localIdentity = "entry"),
                    ValuePath.root.field("chained"),
                )
            val reads = graph.pin(GraphWork())
            (graph.read(EvaluateConfiguration(cursor)) as Evaluation.Failed).reason shouldBe
                com.typewritermc.formula.FormulaFailure.NoTime
            with(reads) { asked({ time }, run = null) { now, _ -> EvaluateConfiguration(cursor, now = now) } } shouldBe Evaluation.Value(42)
        }

        val score = functionUse(parameters = listOf("level" to int), result = int)
        with(ConfigurationWorld(BoxDefinition.id.use(listOf(score)))) {
            change(r, layer(requireNotNull(targets(book).field("scope")), "x" to functionBody("inherited(level + 1)")))
            change(realm, layer(global, "x" to functionBody("if (now >= now) level else 0")))
            val cursor =
                ConfigurationCursor(
                    ConfigurationSources(section, this.style, a),
                    DeclarationOwner.partial(localIdentity = "score"),
                    ValuePath.root.field("x"),
                )
            val function = (graph.read(EvaluateConfiguration(cursor)) as Evaluation.Value).value as FunctionValue
            with(SourceEvaluationEnvironment(graph.pin(GraphWork()), time = { time })) { function.call(listOf(3)) } shouldBe
                Evaluation.Value(4)
        }
    }

    test("overlapping targets keep distinct inherited tails") {
        with(ConfigurationWorld(smithUse)) {
            fun chain(subject: ResourceId) = graph.read(ConfigurationSources(section, smithUse, subject))

            chain(a) shouldBe listOf(s, r, realm)
            chain(b) shouldBe listOf(r, s, realm)
            val path = ValuePath.root.field("name")

            fun cursor(subject: ResourceId) =
                ConfigurationCursor(
                    ConfigurationSources(section, smithUse, subject),
                    DeclarationOwner.partial(localIdentity = "style"),
                    path,
                )

            fun location(id: ResourceId) = ValueLocation.of(id).field("values").field("name")
            graph.read(cursor(a))?.at shouldBe location(realm)
            val scope = requireNotNull(targets(book).field("scope"))
            change(r, layer(scope, "name" to DataValue.UNFILLED))
            val first = requireNotNull(graph.read(cursor(a)))
            first.at shouldBe location(r)
            graph.read(first.inherited)?.at shouldBe location(realm)
            change(s, layer(requireNotNull(targets(book, a).field("scope")), "name" to DataValue.StringValueWrapper("")))
            graph.read(cursor(a))?.at shouldBe location(s)
            graph.read(cursor(b))?.at shouldBe location(r)
            graph.read(requireNotNull(graph.read(cursor(b))).inherited)?.at shouldBe location(s)
            graph.read(first.inherited)?.at shouldBe location(realm)
            change(section, order(realm, s, r))
            chain(b) shouldBe listOf(s, r, realm)
            change(s, targets())
            chain(a) shouldBe listOf(r, realm)
            change(s, targets(b))
            chain(a) shouldBe listOf(r, realm)
            chain(b) shouldBe listOf(s, r, realm)
        }
    }
}

private fun functionBody(text: String): DataValue {
    val record = sourceRecord(ChainedDefinition.id.use(), Chained(Var.Computed(Formula(text))))
    val computed = record.field("chained") as DataValue.NamedWrapper
    return requireNotNull((computed.value.payload as DataValue.RecordWrapper).field("formula"))
}

private class ConfigurationWorld(
    val style: skirout.editor.v1.type_catalog.TypeUse,
) {
    val section = ResourceId(value = "configurations")
    val book = ResourceId(value = "book")
    val a = ResourceId(value = "a")
    val b = ResourceId(value = "b")
    val r = ResourceId(value = "r")
    val s = ResourceId(value = "s")
    val realm = ResourceId(value = "realm")

    fun link(
        id: ResourceId,
        endpoint: EndpointId,
    ) = ListItem(
        id = ItemId(value = id.value),
        value = DataValue.createLink(endpoint = endpoint, target = LinkTarget(resource = id, opposite = null, inlet = null)),
    )

    fun order(vararg sets: ResourceId) =
        AuthoringRecord.of(
            TypeSelection.of(ConfigurationsDefinition.id),
            mapOf("sets" to DataValue.listValue(sets.map { link(it, ConfigurationSets.contract.first.id) })),
        )

    fun layer(
        scope: DataValue,
        vararg fields: Pair<String, DataValue>,
    ) = AuthoringRecord.of(
        TypeSelection.of(ConfigurationSetDefinition.id, mapOf(0 to style)),
        mapOf(
            "scope" to scope,
            "values" to DataValue.named(StandardTypes.Patch.id.namedUse(listOf(style)), DataValue.record(*fields)),
        ),
    )

    fun targets(vararg subjects: ResourceId) =
        layer(
            DataValue.named(
                ConfigurationScopeTargetedDefinition.use,
                DataValue.record("targets" to DataValue.setValue(subjects.map { link(it, ConfigurationTargets.contract.first.id) })),
            ),
        )

    val global = DataValue.named(ConfigurationScopeRealmDefinition.use, DataValue.UNIT)
    private var source =
        RecordSource(
            mapOf(
                section to order(realm, r, s),
                r to targets(book),
                s to targets(book, a),
                realm to layer(global, "name" to DataValue.StringValueWrapper("Default")),
            ),
            owners = mapOf(a to book, b to book),
        )
    val graph = TrackedGraph<ValueSource>(source)

    fun change(
        id: ResourceId,
        record: AuthoringRecord,
    ) {
        val previous = source.records[id]
        source = source.copy(records = source.records + (id to record))
        graph.advance(source, valueChanges(id, previous, record).toSet())
    }
}

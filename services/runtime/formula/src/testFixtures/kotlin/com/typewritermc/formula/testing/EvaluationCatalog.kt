package com.typewritermc.formula.testing

import com.typewritermc.authoring.CompilationUnitDefinition
import com.typewritermc.authoring.RealmSectionDefinition
import com.typewritermc.configurations.ConfigurationDefinition
import com.typewritermc.configurations.ConfigurationScopeDefinition
import com.typewritermc.configurations.ConfigurationScopeManagedDefinition
import com.typewritermc.configurations.ConfigurationScopeRealmDefinition
import com.typewritermc.configurations.ConfigurationScopeTargetedDefinition
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.ConfigurationSets
import com.typewritermc.configurations.ConfigurationTargets
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.configurations.ManagedConfigurationTargets
import com.typewritermc.formula.ContentReferences
import com.typewritermc.formula.Deferred
import com.typewritermc.formula.FormulaDefinition
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.FormulaFailureException
import com.typewritermc.formula.FormulaNativeBindingFactory
import com.typewritermc.formula.FormulaReferenceDefinition
import com.typewritermc.formula.FormulaReferenceNativeBindingFactory
import com.typewritermc.formula.TextSpanDefinition
import com.typewritermc.formula.TextSpanNativeBindingFactory
import com.typewritermc.formula.VarComputedDefinition
import com.typewritermc.formula.VarComputedNativeBindingFactory
import com.typewritermc.formula.VarDefinition
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.formula.VarValueNativeBindingFactory
import com.typewritermc.time.DateDefinition
import com.typewritermc.time.DateNativeBindingFactory
import com.typewritermc.time.DayOfWeekDefinition
import com.typewritermc.time.DayOfWeekNativeBindingFactory
import com.typewritermc.time.TimeZoneDefinition
import com.typewritermc.time.TimeZoneNativeBindingFactory
import com.typewritermc.types.EvaluationValues
import com.typewritermc.types.FactoryNativeBindingRegistry
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.ResourceDefinition
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.asCase
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.ContentTypes
import com.typewritermc.types.catalog.DefaultCheckedCatalog
import com.typewritermc.types.catalog.DerivedFailure
import com.typewritermc.types.catalog.DerivedTarget
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.content
import com.typewritermc.types.catalog.contentField
import com.typewritermc.types.functionUse
import com.typewritermc.types.member
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldDefault
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId

// The catalog and bindings the interpreter runs over: the standard types, Var and Formula, the Kotlin records of
// EvaluationTypes.kt with their generated bindings, and a few content declarations, so code and content records meet
// in one world.

/** The resource that declares the content types of this world. */
val contentOwner: ResourceId = ResourceId(value = "prizes")

private val prizeId: TypeDefinitionId = TypeDefinitionId.content(contentOwner, "prize")

/** A content record `Prize(gold: Int)`, which has no Kotlin class. */
val prizeUse: TypeUse = prizeId.use()

/** An alias of Prize: the type the field `alias` of the declaring resource holds. */
val prizeAliasUse: TypeUse = TypeDefinitionId.contentField(contentOwner, "alias").use()

/** An alias of the alias of Prize: the type the field `award` of the declaring resource holds. */
val awardUse: TypeUse = TypeDefinitionId.contentField(contentOwner, "award").use()

/** An alias of the code record Reward: the type the field `bounty` of the declaring resource holds. */
val bountyUse: TypeUse = TypeDefinitionId.contentField(contentOwner, "bounty").use()

/** An alias of `Box<Reward>`: the type the field `chest` of the declaring resource holds. */
val rewardBoxUse: TypeUse = TypeDefinitionId.contentField(contentOwner, "chest").use()

/** An alias of `(level: Int) -> Int`: the type the field `judging` of the declaring resource holds. */
val judgingUse: TypeUse = TypeDefinitionId.contentField(contentOwner, "judging").use()

private val parcelId: TypeDefinitionId = TypeDefinitionId.content(contentOwner, "parcel")

/** A content record `Parcel(prize: Prize, stage: Stage, route: Route)`, whose fields are content types too. */
val parcelUse: TypeUse = parcelId.use()

private val stageId: TypeDefinitionId = TypeDefinitionId.content(contentOwner, "stage")

/** The content enum `Stage { Packed, Sent }`. */
val stageUse: TypeUse = stageId.use()

private val routeId: TypeDefinitionId = TypeDefinitionId.content(contentOwner, "route")

/** The content union `Route { Pickup, Post(days: Int) }`, of which one case holds a field. */
val routeUse: TypeUse = routeId.use()

private fun content(
    id: TypeDefinitionId,
    vararg fields: Pair<String, TypeUse>,
    parent: TypeDefinitionId? = null,
): TypeDefinition =
    TypeDefinition.partial(
        id = id,
        representation =
            RepresentationTemplate.createRecord(
                fields =
                    fields.map { (name, type) ->
                        FieldDeclaration.partial(owner = FieldOwner(definition = id, name = name), type = type.toTemplate())
                    },
                form = RecordForm.CONCRETE,
            ),
        parents = listOfNotNull(parent?.namedTemplate()),
    )

private fun unitCase(
    union: TypeDefinitionId,
    name: String,
): TypeDefinition =
    TypeDefinition.partial(
        id = union.member(name),
        representation = RepresentationTemplate.createScalar(kind = ScalarKind.UNIT),
        parents = listOf(union.namedTemplate()),
    )

private fun union(
    id: TypeDefinitionId,
    vararg cases: String,
): TypeDefinition =
    TypeDefinition.partial(
        id = id,
        representation =
            RepresentationTemplate.createRecord(
                fields = emptyList(),
                form = RecordForm.createClosed(cases = cases.map { id.member(it).namedTemplate().asCase() }),
            ),
    )

private val parcelDeclarations: List<TypeDefinition> =
    listOf(
        content(parcelId, "prize" to prizeUse, "stage" to stageUse, "route" to routeUse),
        union(stageId, "Packed", "Sent"),
        unitCase(stageId, "Packed"),
        unitCase(stageId, "Sent"),
        union(routeId, "Pickup", "Post"),
        unitCase(routeId, "Pickup"),
        content(routeId.member("Post"), "days" to int, parent = routeId),
    )

private val tallyId: TypeDefinitionId = TypeDefinitionId.content(contentOwner, "tally")

/** A content record `Tally(counts: List<Var<Int>>, rounds: List<Var<List<Int>>>)`: Vars inside lists. */
val tallyUse: TypeUse = tallyId.use()

private val tallyDeclaration: TypeDefinition =
    TypeDefinition.partial(
        id = tallyId,
        representation =
            RepresentationTemplate.createRecord(
                fields =
                    listOf(
                        FieldDeclaration.partial(
                            owner = FieldOwner(definition = tallyId, name = "counts"),
                            type = listType(varType(int)).toTemplate(),
                        ),
                        FieldDeclaration.partial(
                            owner = FieldOwner(definition = tallyId, name = "rounds"),
                            type = listType(varType(listType(int))).toTemplate(),
                        ),
                    ),
                form = RecordForm.CONCRETE,
            ),
    )

private val prizeDeclaration: TypeDefinition =
    TypeDefinition.partial(
        id = prizeId,
        representation =
            RepresentationTemplate.createRecord(
                fields = listOf(FieldDeclaration.partial(owner = FieldOwner(definition = prizeId, name = "gold"), type = int.toTemplate())),
                form = RecordForm.CONCRETE,
            ),
    )

private fun TypeDefinition.withDefaults(vararg defaults: Pair<String, DataValue>): TypeDefinition {
    val record = (representation as RepresentationTemplate.RecordWrapper).value
    val values = defaults.toMap()
    val fields =
        record.fields.map { field ->
            field.copy(fallback = values[field.owner.name]?.let { FieldDefault.partial(owner = field.owner, value = it) })
        }
    return copy(representation = RepresentationTemplate.RecordWrapper(record.copy(fields = fields)))
}

private val codeCatalog: DefaultCheckedCatalog =
    DefaultCheckedCatalog(
        CatalogGeneration(value = "formula evaluation test"),
        formulaCoreDefinitions +
            listOf(
                ConfigurationSetDefinition.definition,
                ConfigurationDefinition.definition,
                ConfigurationsDefinition.definition,
                ConfigurationScopeDefinition.definition,
                ConfigurationScopeManagedDefinition.definition,
                ConfigurationScopeTargetedDefinition.definition,
                ConfigurationScopeRealmDefinition.definition,
                ConfigurationSets.Section.Definition.definition,
                ConfigurationSets.Member.Definition.definition,
                ConfigurationTargets.Source.Definition.definition,
                ManagedConfigurationTargets.Source.Definition.definition,
                CompilationUnitDefinition.definition,
                RealmSectionDefinition.definition,
                GoldDefinition.definition,
                BoxDefinition.definition,
                PrizesDefinition.definition,
                RewardDefinition.definition.withDefaults("chest" to DataValue.BooleanWrapper(false)),
                SettingsDefinition.definition.withDefaults(
                    "first" to DataValue.IntegerWrapper("1"),
                    "second" to DataValue.IntegerWrapper("2"),
                    "third" to DataValue.IntegerWrapper("3"),
                    "fourth" to DataValue.IntegerWrapper("4"),
                    "fifth" to DataValue.IntegerWrapper("5"),
                ),
                SeasonDefinition.definition,
                CoinsDefinition.definition,
                DoorDefinition.definition,
                DoorOpenDefinition.definition,
                DoorClosedDefinition.definition,
                PaymentDefinition.definition,
                PaymentMoneyDefinition.definition,
                PaymentFreeDefinition.definition,
                MoodDefinition.definition,
                CrewDefinition.definition,
                MeasureDefinition.definition,
                SmithDefinition.definition,
                SignalDefinition.definition,
                SignalQuietDefinition.definition,
                SignalTunedDefinition.definition,
                ChainedDefinition.definition,
                ScoringDefinition.definition,
                RewardStyleDefinition.definition,
                HaulDefinition.definition,
                LootDefinition.definition,
                JudgedDefinition.definition,
                NoticeDefinition.definition,
                NoticePartDefinition.definition,
                DateDefinition.definition,
                DayOfWeekDefinition.definition,
                TimeZoneDefinition.definition,
            ) + SeasonDefinition.cases + DayOfWeekDefinition.cases,
    )

/** The code catalog plus Prize, its alias, an alias of that alias, aliases of code types, Tally, and Parcel with its unions. */
val evaluationCatalog: CheckedCatalog =
    codeCatalog.withContent(
        object : ContentTypes {
            override fun written(owner: ResourceId): List<TypeDefinition> =
                if (owner ==
                    contentOwner
                ) {
                    listOf(prizeDeclaration, tallyDeclaration) + parcelDeclarations
                } else {
                    emptyList()
                }

            override fun heldType(
                owner: ResourceId,
                field: String,
            ): TypeUse? =
                when {
                    owner != contentOwner -> null
                    field == "alias" -> prizeUse
                    field == "award" -> prizeAliasUse
                    field == "bounty" -> RewardDefinition.id.use()
                    field == "judging" -> functionUse(parameters = listOf("level" to int), result = int)
                    field == "chest" -> BoxDefinition.id.use(listOf(RewardDefinition.id.use()))
                    else -> null
                }

            override fun derived(
                owner: ResourceId,
                key: String,
            ): DerivedTarget = DerivedTarget.Missing(DerivedFailure.NoBlock)
        },
    )

/** The native bindings of this world over [evaluationCatalog]. */
val evaluationBindings: NativeBindingRegistry =
    FactoryNativeBindingRegistry(
        codeCatalog,
        listOf(
            FormulaNativeBindingFactory,
            FormulaReferenceNativeBindingFactory,
            TextSpanNativeBindingFactory,
            VarValueNativeBindingFactory,
            VarComputedNativeBindingFactory,
            GoldNativeBindingFactory,
            BoxNativeBindingFactory,
            RewardNativeBindingFactory,
            SettingsNativeBindingFactory,
            SeasonNativeBindingFactory,
            CoinsNativeBindingFactory,
            DoorOpenNativeBindingFactory,
            DoorClosedNativeBindingFactory,
            PaymentMoneyNativeBindingFactory,
            PaymentFreeNativeBindingFactory,
            MoodNativeBindingFactory,
            CrewNativeBindingFactory,
            MeasureNativeBindingFactory,
            SmithNativeBindingFactory,
            SignalQuietNativeBindingFactory,
            SignalTunedNativeBindingFactory,
            ChainedNativeBindingFactory,
            RewardStyleNativeBindingFactory,
            HaulNativeBindingFactory,
            LootNativeBindingFactory,
            NoticeNativeBindingFactory,
            NoticePartNativeBindingFactory,
            DateNativeBindingFactory,
            DayOfWeekNativeBindingFactory,
            TimeZoneNativeBindingFactory,
        ),
    ).over(evaluationCatalog)

/** [use] resolved in this world; fails when it does not resolve. */
fun checkedUse(use: TypeUse): CheckedType =
    when (val resolved = evaluationCatalog.resolve(use)) {
        is Resolution.Ready -> resolved.value
        is Resolution.Invalid -> error("$use does not resolve: ${resolved.diagnostics}")
    }

/** The native binding of [use] in this world. */
fun binding(use: TypeUse): NativeBinding<*> = evaluationBindings.bind(checkedUse(use))

/** A record of [use] built from [fields] through its Kotlin constructor, as a formula constructor builds it. */
fun construct(
    use: TypeUse,
    fields: Map<String, Any?>,
): Any? = evaluationBindings.construct(checkedUse(use), fields, valuesResolving())

/**
 * Evaluation values whose only unevaluated values are [deferred], each standing for its value. A failure is the
 * provider failure an interpreter would give.
 */
fun valuesResolving(vararg deferred: Pair<Deferred, Any?>): EvaluationValues =
    object : EvaluationValues {
        private val answers = deferred.toMap()

        override fun resolve(value: Any?): Any? = if (value is Deferred) answers.getValue(value) else value

        override fun force(value: Any?): Any? = resolve(value)

        override fun fail(message: String): Nothing = throw FormulaFailureException(FormulaFailure.ProviderThrew(message))
    }

package com.typewritermc.formula.testing

import com.typewritermc.authoring.of
import com.typewritermc.formula.ContentReferences
import com.typewritermc.formula.CoreFormulas
import com.typewritermc.formula.FormulaDefinition
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.FormulaReferenceDefinition
import com.typewritermc.formula.FunctionReads
import com.typewritermc.formula.LiveRead
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.TextSpanDefinition
import com.typewritermc.formula.VarComputedDefinition
import com.typewritermc.formula.VarDefinition
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.check.FormulaEnvironment
import com.typewritermc.formula.check.FormulaNames
import com.typewritermc.formula.check.NameMeaning
import com.typewritermc.formula.check.ReferencedValue
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.checkFormula
import com.typewritermc.formula.stdlib.CollectionFormulasGeneratedFormulaProvider
import com.typewritermc.formula.stdlib.NumberFormulasGeneratedFormulaProvider
import com.typewritermc.formula.stdlib.OrderFormulasGeneratedFormulaProvider
import com.typewritermc.formula.stdlib.TextFormulasGeneratedFormulaProvider
import com.typewritermc.formula.stdlib.TimeFormulasGeneratedFormulaProvider
import com.typewritermc.types.ResourceDefinition
import com.typewritermc.types.ResourceId
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.asCase
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.DefaultCheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.floatScalar
import com.typewritermc.types.functionUse
import com.typewritermc.types.integerScalar
import com.typewritermc.types.member
import com.typewritermc.types.memberName
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.nullable
import com.typewritermc.types.qualified
import com.typewritermc.types.template
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldDefault
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.FloatWidth
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ResourceMatchTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeId
import skirout.editor.v1.type_catalog.TypeParameter
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse

// The checker's test world: a small catalog, a few providers and the resources in scope, stated here once so each
// checker case reads as source, expected type and answer.

val int: TypeUse = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use
val long: TypeUse = integerScalar(IntegerWidth.SIGNED_SIXTY_FOUR).use
val float: TypeUse = floatScalar(FloatWidth.THIRTY_TWO).use
val double: TypeUse = floatScalar(FloatWidth.SIXTY_FOUR).use
val decimal: TypeUse = ScalarKind.DECIMAL.use
val string: TypeUse = ScalarKind.TEXT.use
val boolean: TypeUse = ScalarKind.BOOLEAN.use
val instant: TypeUse = ScalarKind.TIMESTAMP.use
val duration: TypeUse = ScalarKind.DURATION.use

fun nullable(type: TypeUse): TypeUse = type.nullable()

fun listType(item: TypeUse): TypeUse = StandardTypes.list.use(listOf(item))

val intRange: TypeUse = StandardTypes.intRange.use()

fun mapType(
    key: TypeUse,
    value: TypeUse,
): TypeUse = StandardTypes.map.use(listOf(key, value))

/** A reference to a resource of [target], as content and formulas see it. */
fun refType(target: TypeUse): TypeUse =
    ContentReferences.Source.Definition.id
        .use(listOf(target))

/** The function type with these [parameters] and [context], returning [result]. */
fun function(
    vararg parameters: Pair<String, TypeUse>,
    context: List<Pair<String, TypeUse>> = emptyList(),
    result: TypeUse,
): TypeUse = functionUse(context = context, parameters = parameters.toList(), result = result)

private fun typeId(name: String): TypeDefinitionId = TypeDefinitionId.qualified("formula-test", name)

/** The record [id] with [fields] of [form] under [parents]; a constructor may leave out the fields in [defaulted]. */
private fun record(
    id: TypeDefinitionId,
    fields: List<Pair<String, TypeUse>> = emptyList(),
    form: RecordForm = RecordForm.CONCRETE,
    parents: List<TypeDefinitionId> = emptyList(),
    defaulted: Map<String, DataValue> = emptyMap(),
): TypeDefinition =
    TypeDefinition.partial(
        id = id,
        representation =
            RepresentationTemplate.createRecord(
                fields =
                    fields.map { (name, type) ->
                        FieldDeclaration.partial(
                            owner = FieldOwner(definition = id, name = name),
                            type = type.toTemplate(),
                            fallback =
                                defaulted[name]?.let {
                                    FieldDefault.partial(
                                        owner = FieldOwner(definition = id, name = name),
                                        value = it,
                                    )
                                },
                        )
                    },
                form = form,
            ),
        parents = parents.map { it.namedTemplate() },
    )

private fun unitCase(id: TypeDefinitionId): TypeDefinition =
    TypeDefinition.partial(
        id = id,
        representation = RepresentationTemplate.createScalar(kind = ScalarKind.UNIT),
        parents =
            listOfNotNull(
                (id.typeId as? TypeId.MemberWrapper)
                    ?.value
                    ?.let {
                        TypeDefinitionId(typeId = it.owner, revision = 1)
                    }?.namedTemplate(),
            ),
    )

private fun closed(
    id: TypeDefinitionId,
    vararg cases: String,
): TypeDefinition = record(id, form = RecordForm.createClosed(cases = cases.map { id.member(it).namedTemplate().asCase() }))

private val entityId = typeId("Entity")
private val namedId = typeId("Named")
private val npcId = typeId("Npc")
private val playerId = typeId("Player")
private val itemId = typeId("Item")
private val rewardId = typeId("Reward")
private val doorId = typeId("Door")
private val paymentId = typeId("Payment")
private val animalId = typeId("Animal")
private val catId = typeId("Cat")
private val smithId = typeId("Smith")
private val townId = typeId("Town")
val energyId = typeId("Energy")
private val tallyId = typeId("Tally")
private val goneId = typeId("Gone")
private val guildId = typeId("Guild")
private val anyGuildId = typeId("AnyGuild")
private val shopId = typeId("Shop")
private val joinedId = typeId("Joined")

val npc: TypeUse = npcId.use()
val player: TypeUse = playerId.use()
val item: TypeUse = itemId.use()
val reward: TypeUse = rewardId.use()
val door: TypeUse = doorId.use()
val payment: TypeUse = paymentId.use()
val smithType: TypeUse = smithId.use()

/** One stored row of a variable that keeps an [item] or nothing for each player. */
val joined: TypeUse = joinedId.use()

/** A record with a function field, `price(level)`. */
val shop: TypeUse = shopId.use()

/** A link to a guild whatever its key type, as `Ref<E, Guild<*>>` lowers. */
val anyGuildType: TypeUse = anyGuildId.use()

/** `Guild<K>`: a resource with fields that need no argument (`name`, `home`) and one that needs `K` (`keys`). */
private val guild: TypeDefinition =
    ParameterKey(owner = guildId, index = 0).let { key ->
        TypeDefinition.partial(
            id = guildId,
            parameters = listOf(TypeParameter.partial(key = key, name = "K")),
            representation =
                RepresentationTemplate.createRecord(
                    fields =
                        listOf(
                            "name" to string.toTemplate(),
                            "home" to refType(townId.use()).toTemplate(),
                            "keys" to StandardTypes.list.template(listOf(TypeTemplate.ParameterWrapper(key))),
                        ).map { (name, type) ->
                            FieldDeclaration.partial(owner = FieldOwner(definition = guildId, name = name), type = type)
                        },
                    form = RecordForm.CONCRETE,
                ),
            parents = listOf(ResourceDefinition.id.namedTemplate()),
        )
    }

/** The link type of [anyGuildType]: its target is the guild definition, with no argument. */
private val anyGuild: TypeDefinition =
    TypeDefinition.partial(
        id = anyGuildId,
        representation =
            RepresentationTemplate.createLink(
                endpoint = EndpointId(value = anyGuildId.toString()),
                target = ResourceMatchTemplate.DefinitionWrapper(guildId),
            ),
    )

/** A `Var` holding [value] whose formulas read nothing, as `Var<T>` lowers. */
fun varType(value: TypeUse): TypeUse = VarDefinition.id.use(listOf(value, functionUse(result = value)))

/** The definitions every formula test catalog holds: the standard types, resources, references, Vars and formulas. */
val formulaCoreDefinitions: List<TypeDefinition> =
    StandardTypes.definitions +
        listOf(
            ResourceDefinition.definition,
            ContentReferences.Source.Definition.definition,
            VarDefinition.definition,
            VarValueDefinition.definition,
            VarComputedDefinition.definition,
            FormulaDefinition.definition,
            FormulaReferenceDefinition.definition,
            TextSpanDefinition.definition,
        )

private val testCatalog =
    DefaultCheckedCatalog(
        CatalogGeneration(value = "formula checker test"),
        formulaCoreDefinitions +
            listOf(
                record(entityId, form = RecordForm.OPEN),
                record(namedId, form = RecordForm.OPEN),
                record(npcId, listOf("name" to string), parents = listOf(entityId, namedId)),
                record(playerId),
                record(itemId, listOf("is_ok" to boolean)),
                record(rewardId, listOf("gold" to int, "chest" to boolean), defaulted = mapOf("chest" to DataValue.BooleanWrapper(false))),
                closed(doorId, "Open", "Closed"),
                unitCase(doorId.member("Open")),
                unitCase(doorId.member("Closed")),
                closed(paymentId, "Money", "Free"),
                record(paymentId.member("Money"), listOf("amount" to int), parents = listOf(paymentId)),
                unitCase(paymentId.member("Free")),
                record(animalId, form = RecordForm.OPEN),
                record(catId, parents = listOf(animalId)),
                record(townId, listOf("name" to string), parents = listOf(ResourceDefinition.id)),
                record(
                    smithId,
                    listOf(
                        "name" to string,
                        "mood" to varType(int),
                        "home" to refType(townId.use()),
                        "ratings" to listType(varType(int)),
                        "marks" to mapType(string, varType(int)),
                        "ledger" to varType(listType(varType(int))),
                        "tallies" to listType(tallyId.use()),
                    ),
                    parents = listOf(ResourceDefinition.id),
                ),
                record(energyId, listOf("amount" to int)),
                record(joinedId, listOf("protagonist" to player, "value" to nullable(item))),
                record(shopId, listOf("price" to function("level" to int, result = int))),
                record(tallyId, listOf("count" to varType(int), "extras" to listType(varType(int)))),
                guild,
                anyGuild,
            ),
    )

/** The code types formulas name by their source name, each declared by the extension its id's namespace names. */
private val catalogNames: Map<String, List<CatalogType>> =
    listOf(entityId, namedId, npcId, playerId, itemId, rewardId, doorId, paymentId, animalId, catId, townId)
        .map { (it.typeId as TypeId.QualifiedWrapper).value to it.use() }
        .groupBy({ (id, _) -> id.name }, { (id, use) -> CatalogType(use, ExtensionName.of(id.namespace)) })

/** A provider function with these slots; the checker never runs it. */
private fun provider(
    name: String,
    receiver: TypeUse? = null,
    parameters: List<Pair<String, TypeUse>> = emptyList(),
    result: TypeUse,
    called: String = "this",
): FormulaFunction =
    FormulaFunction(
        name = name,
        typeParameters = emptyList(),
        signature =
            FunctionTypeTemplate(
                context = listOfNotNull(receiver?.let { FunctionParameterTemplate(name = called, type = it.toTemplate()) }),
                parameters = parameters.map { (slot, type) -> FunctionParameterTemplate(name = slot, type = type.toTemplate()) },
                result = result.toTemplate(),
            ),
        defaulted = emptySet(),
    ) { error("The checker test world does not run providers.") }

/** `fun <T : Entity> T.rank(): Int`, `fun <T : Entity> loudest(of: List<T>): T` and `fun <T : Entity> List<T>.rankAll(): Int`. */
private val boundedProviders: List<FormulaFunction> =
    listOf("rank", "loudest", "rankAll").map { name ->
        val key = ParameterKey(owner = TypeDefinitionId.qualified("formula-test", name), index = 0)
        val t = TypeTemplate.ParameterWrapper(key)
        val list = StandardTypes.list.template(listOf(t))
        val receiver = FunctionParameterTemplate(name = "this", type = if (name == "rankAll") list else t)
        val context = if (name == "loudest") emptyList() else listOf(receiver)
        val parameters = if (name == "loudest") listOf(FunctionParameterTemplate(name = "of", type = list)) else emptyList()
        val result = if (name == "loudest") t else int.toTemplate()
        FormulaFunction(
            name = name,
            typeParameters = listOf(TypeParameter(key = key, name = "T", bounds = listOf(entityId.template()), derived = false)),
            signature = FunctionTypeTemplate(context = context, parameters = parameters, result = result),
            defaulted = emptySet(),
        ) { error("The checker test world does not run providers.") }
    }

/** A live number of a player, which `pulse.all` reads for everyone. */
private val pulse: FormulaFunction =
    provider("pulse", receiver = player, result = int, called = "protagonist").let { one ->
        fun live(
            signature: FunctionTypeTemplate,
            all: FormulaFunction? = null,
        ) = FormulaFunction("pulse", emptyList(), signature, emptySet(), FunctionReads(LiveRead(all)), invoke = one.invoke)
        live(one.signature, all = live(provider("pulse", result = listType(int)).signature))
    }

private val testFunctions: Map<String, List<FormulaFunction>> =
    (
        CollectionFormulasGeneratedFormulaProvider().functions +
            NumberFormulasGeneratedFormulaProvider().functions +
            OrderFormulasGeneratedFormulaProvider().functions +
            TextFormulasGeneratedFormulaProvider().functions +
            TimeFormulasGeneratedFormulaProvider().functions +
            CoreFormulas.functions +
            listOf(
                provider("double", parameters = listOf("x" to int), result = int),
                provider("distanceTo", receiver = npc, result = int),
                provider("distanceTo", receiver = entityId.use(), result = int),
                provider("tie", receiver = namedId.use(), result = int),
                provider("tie", receiver = entityId.use(), result = int),
                provider("heal", receiver = entityId.use(), parameters = listOf("by" to int), result = int),
                provider("heal", receiver = npc, parameters = listOf("by" to long), result = int),
                provider("heal", receiver = npc, parameters = listOf("by" to double), result = int),
                provider("needsPlayer", receiver = player, result = int, called = "protagonist"),
                provider("spot", receiver = npc, result = int, called = "npc"),
                provider("spot", receiver = player, result = int, called = "protagonist"),
                pulse,
            ) +
            boundedProviders
    ).groupBy(FormulaFunction::name)

/** A resource in the test world: what naming it gives, and for a `Definition<Type>` the type it holds. */
data class WorldResource(
    val name: String,
    val naming: TypeUse,
    val typeValue: TypeUse? = null,
    val id: ResourceId = ResourceId(name),
    /** What it is kept for, when it is a variable. */
    val keys: Map<String, TypeUse>? = null,
    /** The fields of its things, when it is a variable that holds fields. [naming] is then the type of a thing. */
    val fields: Map<String, TypeUse>? = null,
    /** What each of its stored rows is, when it is a variable. A case that lists rows of one value says their record here. */
    val row: TypeUse? = keys?.let { naming },
    /** Whether a formula gives what it holds, or what it starts with when it is a variable. */
    val computed: Boolean = false,
)

val typeOfTypes: TypeUse = ScalarKind.TYPE.use

/** The resources in scope for every checker case. */
val checkerResources: List<WorldResource> =
    listOf(
        WorldResource("bonus", function("level" to int, result = int)),
        WorldResource("items", listType(int)),
        WorldResource("stock", listType(item)),
        WorldResource("flag", boolean),
        WorldResource("maybe", nullable(int)),
        WorldResource("smith", refType(smithType)),
        WorldResource("anyGuild", anyGuildType),
        WorldResource("npc", npc),
        WorldResource("twin", int, id = ResourceId("twin-1")),
        WorldResource("twin", int, id = ResourceId("twin-2")),
        WorldResource("a", string),
        WorldResource("door", door),
        WorldResource("payment", payment),
        WorldResource("pet", animalId.use()),
        WorldResource("level", int),
        WorldResource("ghost", goneId.use()),
        WorldResource("Energy", typeOfTypes, typeValue = energyId.use()),
        WorldResource("Shape", typeOfTypes),
    )

/**
 * The checker's environment over [resources], with the targets in [deleted] gone. The [books] are imported, each under
 * the name it goes by, so scope has what they hold where [resources] has nothing of that name.
 */
class CheckerWorld(
    private val resources: List<WorldResource> = checkerResources,
    private val deleted: Set<ResourceId> = emptySet(),
    private val books: Map<String, List<WorldResource>> = emptyMap(),
    /** What each reusable book shows of its uses. What naming such a book gives is what a use of it is. */
    private val reused: Map<WorldResource, List<WorldResource>> = emptyMap(),
) : FormulaEnvironment,
    FormulaNames {
    private val present get() = (resources + books.values.flatten() + reused.keys + reused.values.flatten()).filterNot { it.id in deleted }

    override fun resolve(use: TypeUse): Resolution<CheckedType> = testCatalog.resolve(use)

    override fun expand(use: TypeUse): TypeUse = testCatalog.expand(use)

    override fun unappliedType(definition: TypeDefinitionId): Resolution<ResourceType> =
        testCatalog.authoredTypeOf(TypeSelection.of(definition))

    override fun inScope(name: String): List<ResourceId> =
        listOf(resources, books.values.flatten() + reused.keys)
            .map { level -> level.filter { it.name == name && it in present }.map(WorldResource::id) }
            .firstOrNull { it.isNotEmpty() }
            .orEmpty()

    override fun inBook(
        book: String,
        name: String,
    ): List<ResourceId>? = books[book]?.filter { it.name == name && it in present }?.map(WorldResource::id)

    override fun bookOf(target: ResourceId): String? = books.entries.firstOrNull { (_, held) -> held.any { it.id == target } }?.key

    override fun bookNames(): Set<String> = books.keys

    override fun namesIn(book: String): Set<String> = books[book].orEmpty().mapTo(linkedSetOf(), WorldResource::name)

    override fun functions(name: String): List<FormulaFunction> = testFunctions[name].orEmpty()

    override fun reference(target: ResourceId): ReferencedValue? =
        present
            .firstOrNull { it.id == target }
            ?.let { ReferencedValue(it.naming, it.keys.orEmpty(), it.row, it.fields, isBook = it in reused) }

    override fun bookOfUse(type: TypeUse): ResourceId? = reused.keys.firstOrNull { it.naming == type }?.id

    override fun reusedIn(target: ResourceId): ResourceId? =
        reused.entries
            .firstOrNull { (_, held) -> held.any { it.id == target } }
            ?.key
            ?.id

    override val standsIn: ResourceId = ResourceId("here")

    override fun shownOf(book: ResourceId): Map<String, List<ResourceId>> =
        reused.entries
            .firstOrNull { it.key.id == book }
            ?.value
            .orEmpty()
            .groupBy(WorldResource::name, WorldResource::id)

    override fun isComputed(target: ResourceId): Boolean = present.any { it.id == target && it.computed }

    override fun thingOf(type: TypeUse): ResourceId? = present.firstOrNull { it.fields != null && it.naming == type }?.id

    override fun catalogTypeNamed(name: String): List<CatalogType> = catalogNames[name].orEmpty()

    override fun extensions(): Set<ExtensionName> = catalogNames.values.flatMapTo(linkedSetOf()) { types -> types.map { it.extension } }

    override fun typeValue(target: ResourceId): TypeUse? = present.firstOrNull { it.id == target }?.typeValue

    override fun isMissing(id: TypeDefinitionId): Boolean = id == goneId

    override fun scopeNames(): Set<String> = present.mapTo(linkedSetOf(), WorldResource::name)

    override fun functionNames(): Set<String> = testFunctions.keys

    override fun typeNames(): Set<String> = catalogNames.keys

    override fun nameOf(resource: ResourceId): String? = present.firstOrNull { it.id == resource }?.name
}

/**
 * Checks [source] against [expected] as a saved formula: its names bound the way a commit binds them, each name
 * with exactly one resource candidate referencing it. A function typed [expected] is the function the source is the
 * body of; a null one asks the checker to infer the type.
 */
fun check(
    source: String,
    expected: TypeUse?,
    world: FormulaEnvironment = CheckerWorld(),
): CheckedFormula = checkBound(bind(source, expected, world), expected, world)

/** As [check], with every reference the commit bound emptied, as a delete of its target leaves it stored. */
fun checkWithEmptied(
    source: String,
    expected: TypeUse?,
): CheckedFormula {
    val bound = bind(source, expected, CheckerWorld())
    return checkBound(bound.copy(references = bound.references.map { it.copy(target = null) }), expected, CheckerWorld())
}

/** As [check], with every reference the commit bound still filled while its target gives no type. */
fun checkWithTargetsGone(
    source: String,
    expected: TypeUse?,
): CheckedFormula {
    val bound = bind(source, expected, CheckerWorld())
    val gone = bound.references.mapNotNull { it.target }.toSet()
    return checkBound(bound, expected, CheckerWorld(deleted = gone))
}

/** [source] as a commit stores it: each name with exactly one candidate references it. */
fun bind(
    source: String,
    expected: TypeUse?,
    world: FormulaEnvironment,
): StoredFormula {
    var bound = StoredFormula(source)
    while (true) {
        val found =
            checkBound(bound, expected, world)
                .names
                .filter { it.meaning == NameMeaning.Unknown || it.meaning == NameMeaning.Provider || it.meaning == NameMeaning.CatalogType }
                .mapNotNull { it.binding }
        // What a variable takes its keys from is asked only once its own name is bound.
        if (found.isEmpty()) return bound
        bound = bound.copy(references = bound.references + found)
    }
}

private fun checkBound(
    formula: StoredFormula,
    expected: TypeUse?,
    world: FormulaEnvironment,
): CheckedFormula =
    with(world) {
        val body = expected?.let { (it as? TypeUse.FunctionWrapper)?.value }
        if (body != null) {
            checkFormula(formula, body.context, body.parameters, body.result)
        } else {
            checkFormula(formula, emptyList(), emptyList(), expected)
        }
    }

/** What a checker case expects: a type with no problems, or a problem with this code. */
sealed interface CheckAnswer {
    data class Typed(
        val type: TypeUse,
    ) : CheckAnswer {
        override fun toString(): String = "type ${type.shown}"
    }

    data class Problem(
        val code: String,
        val at: TextSpan?,
    ) : CheckAnswer {
        override fun toString(): String = listOfNotNull(code, at?.let { "at ${it.start}..${it.end}" }).joinToString(" ")
    }
}

fun type(type: TypeUse): CheckAnswer = CheckAnswer.Typed(type)

/** A problem with [code], at the span from `at.first` to `at.last`, end exclusive, when [at] is given. */
fun problem(
    code: String,
    at: IntRange? = null,
): CheckAnswer = CheckAnswer.Problem(code, at?.let { TextSpan(it.first, it.last) })

fun row(
    source: String,
    expected: TypeUse?,
    answer: CheckAnswer,
): Triple<String, TypeUse?, CheckAnswer> = Triple(source, expected, answer)

/** Asserts the checker gave [answer]: the type and no problems, or no type and a problem with that code and span. */
infix fun CheckedFormula.shouldAnswer(answer: CheckAnswer) {
    withClue("problems: $problems") {
        when (answer) {
            is CheckAnswer.Typed -> {
                problems.shouldBeEmpty()
                type shouldBe answer.type
            }

            is CheckAnswer.Problem -> {
                type shouldBe null
                problems.map { it.code } shouldContain answer.code
                answer.at?.let { span -> problems.filter { it.code == answer.code }.map { it.span } shouldContain span }
            }
        }
    }
}

/** A short name for a type, for test names. */
val TypeUse?.shown: String get() =
    this?.let {
        com.typewritermc.formula.check
            .shown(it)
    } ?: "nothing"

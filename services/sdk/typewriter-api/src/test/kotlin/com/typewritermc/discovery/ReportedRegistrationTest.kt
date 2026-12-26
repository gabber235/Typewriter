package com.typewritermc.discovery

import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineDefinition
import com.typewritermc.identity.EngineId
import com.typewritermc.presentation.PresentationBuildBinding
import com.typewritermc.presentation.PresentationBuildResult
import com.typewritermc.presentation.PresentationProvider
import com.typewritermc.presentation.of
import com.typewritermc.stored.Reported
import com.typewritermc.stored.ReportedChoices
import com.typewritermc.stored.ServerReport
import com.typewritermc.types.integerScalar
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.qualified
import com.typewritermc.types.template
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.catalog.PresentationDescriptor
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.catalog.PresentationTarget
import skirout.editor.v1.presentation.AxisChild
import skirout.editor.v1.presentation.ChildrenElement
import skirout.editor.v1.presentation.PresentationDependencies
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.presentation.PresentationNode
import skirout.editor.v1.presentation.SearchProvider
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.PresentationId
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import kotlin.reflect.KClass

private data class Skill(
    val name: String,
)

private data class SkillFacts(
    val highest: Int,
)

private data class SkillReport(
    override val engine: Engine,
    val skills: Map<Skill, SkillFacts>,
) : ServerReport

private interface SkillHolder {
    val skill: Skill
    val level: Int
}

private data class SkillReward(
    override val skill: Skill,
    override val level: Int,
) : SkillHolder

private open class SkillReports :
    Reported<Skill, SkillReport, SkillFacts>(
        Skill::class,
        SkillReport::class,
        SkillFacts::class,
        "skill",
        Skill::name,
        SkillReport::skills,
    )

private object Skills : SkillReports()

private object Rewards : ReportedChoices<SkillReward, Skill, SkillFacts>(
    type = SkillReward::class,
    reported = Skills,
    key = SkillReward::skill,
    plain = { SkillReward(it, 1) },
    named = { "${it.skill.name} ${it.level}" },
    written = { SkillReward(Skill(it.substringBefore(' ')), it.substringAfter(' ').toInt()) },
    continued = { text, facts -> facts(Skill(text)).map { SkillReward(Skill(text), it.highest) } },
    describe = { reward, facts -> "${facts.highest - reward.level} levels to go" },
)

/** What a server says of itself, which any artifact may register since it declares only the facts. */
private open class SkillServers :
    Reported<Engine, SkillReport, SkillFacts>(
        Engine::class,
        SkillReport::class,
        SkillFacts::class,
        "server",
        { it.id.value },
        { report -> mapOf(report.engine to SkillFacts(report.skills.size)) },
    )

private object Servers : SkillServers()

private object MoreServers : SkillServers()

private object MoreSkills : SkillReports()

private val FACTS = TypeDefinitionId.qualified("skills", "SkillFacts")
private val SKILL = TypeDefinitionId.qualified("skills", "Skill")
private val REPORT = TypeDefinitionId.qualified("skills", "SkillReport")
private val REWARD = TypeDefinitionId.qualified("rewards", "SkillReward")

private val INT = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use.toTemplate()

private fun skillFacts(): TypeDefinition =
    TypeDefinition.partial(
        id = FACTS,
        representation =
            RepresentationTemplate.createRecord(
                fields = listOf(FieldDeclaration.partial(owner = FieldOwner(definition = FACTS, name = "highest"), type = INT)),
                form = RecordForm.CONCRETE,
            ),
    )

/** What load keeps of what extensions say servers report. */
val ReportedRegistrationTest by testSuite {
    fun declaration(
        origin: ProviderOrigin,
        id: TypeDefinitionId,
        type: KClass<*>,
    ) = OwnedTypeDeclaration(origin, emptyRecord(id), nativeClass = type)

    /** The skill types of one artifact, a reward that another one declares, and what [dynamics] register. */
    fun catalog(
        vararg dynamics: OwnedDynamic,
        presentations: List<OwnedPresentation> = emptyList(),
    ): CatalogAssembly =
        CatalogContributions(
            declarations =
                listOf(
                    declaration(BOARD_ARTIFACT, SKILL, Skill::class),
                    declaration(BOARD_ARTIFACT, REPORT, SkillReport::class),
                    OwnedTypeDeclaration(BOARD_ARTIFACT, skillFacts(), nativeClass = SkillFacts::class),
                    declaration(OTHER_ARTIFACT, REWARD, SkillReward::class),
                ),
            dynamics = dynamics.toList(),
            presentations = presentations,
        ).assemble(CatalogAssemblyContext(CatalogGeneration(value = "reported")))

    fun assemble(vararg dynamics: OwnedDynamic): CollectedDynamics = catalog(*dynamics).dynamics

    fun CollectedDynamics.codes() = failures.map { it.provider.origin to it.code }

    test("a report lists the values of a key type, and a limit on a contract also holds for a type another extension declares") {
        val dynamics =
            assemble(
                binder(BOARD_ARTIFACT) {
                    reported(Skills)
                    fits(SkillHolder::class, Skills, SkillHolder::skill, SkillHolder::level) { holder, facts ->
                        "too high".takeIf { holder.level > facts.highest }
                    }
                },
            )

        dynamics.failures shouldBe emptyList()
        dynamics.reported.reports shouldBe setOf(REPORT)
        val skill = dynamics.reported.key(SKILL).shouldNotBeNull()
        val report = SkillReport(Engine(EngineId("survival")), mapOf(Skill("mining") to SkillFacts(50)))
        skill.named(Skill("mining")) shouldBe "mining"
        val limit = dynamics.reported.limits(REWARD).single()
        val reward = SkillReward(Skill("mining"), 60)
        limit.field shouldBe "level"
        limit.blocks shouldBe true
        limit.problem(reward, skill.facts(report).shouldNotBeNull().getValue(limit.key(reward))) shouldBe "too high"
        limit.problem(reward.copy(level = 50), SkillFacts(50)) shouldBe null
    }

    test("formulas read each field a server says of a value, given that value and the server") {
        val functions = assemble(binder(BOARD_ARTIFACT) { reported(Skills) }).reported.functions
        val highest = functions.single { it.name == "highest" }

        highest.name shouldBe "highest"
        highest.reported shouldBe true
        highest.signature.context.map { it.name to it.type } shouldBe
            listOf("this" to SKILL.template(), "engine" to EngineDefinition.id.template())
        highest.signature.parameters shouldBe emptyList()
        highest.signature.result shouldBe INT
    }

    test("formulas ask whether a server has a value, which is no use of the value") {
        val asks = assemble(binder(BOARD_ARTIFACT) { reported(Skills) }).reported.functions.single { it.name == "isOnServer" }

        asks.reads.reported shouldBe true
        asks.reads.presence shouldBe true
        asks.signature.context.map { it.name to it.type } shouldBe
            listOf("this" to SKILL.template(), "engine" to EngineDefinition.id.template())
        asks.signature.result shouldBe ScalarKind.BOOLEAN.use.toTemplate()
    }

    test("what a server says of itself is read from the server alone, and lists no values to choose or check") {
        val dynamics =
            assemble(
                binder(BOARD_ARTIFACT) {
                    reported(Servers)
                    fitsServer(SkillReward::class, Servers, SkillReward::level) { reward, facts ->
                        "too high".takeIf { reward.level > facts.highest }
                    }
                },
            )

        dynamics.failures shouldBe emptyList()
        val reported = dynamics.reported
        reported.reports shouldBe setOf(REPORT)
        reported.key(EngineDefinition.id) shouldBe null
        reported.concerns(EngineDefinition.id) shouldBe false
        val server = reported.asked(REPORT).shouldNotBeNull()
        server.isOfServer shouldBe true
        reported.functions.map { it.name } shouldBe listOf("highest")
        reported.functions
            .single()
            .signature.context
            .map { it.name to it.type } shouldBe listOf("this" to EngineDefinition.id.template())
        val limit = reported.limits(REWARD).single()
        limit.reported shouldBe server
        limit.problem(SkillReward(Skill("mining"), 60), SkillFacts(50)) shouldBe "too high"
    }

    test("two things servers say of themselves under one name leave the first") {
        val dynamics = assemble(binder(BOARD_ARTIFACT) { reported(Servers) }, binder(OTHER_ARTIFACT) { reported(MoreServers) })

        dynamics.codes() shouldBe listOf(OTHER_ARTIFACT to "duplicate_server_fact")
        dynamics.reported.functions.map { it.name } shouldBe listOf("highest")
    }

    test("a report that cannot tell which values its server has differs from one that says it has none") {
        val unsure =
            Reported<Skill, SkillReport, SkillFacts>(
                Skill::class,
                SkillReport::class,
                SkillFacts::class,
                "skill",
                Skill::name,
                { report -> report.skills.takeIf { it.isNotEmpty() } },
            )

        fun facts(reported: Reported<*, *, *>) =
            assemble(binder(BOARD_ARTIFACT) { reported(reported) })
                .reported
                .key(SKILL)
                .shouldNotBeNull()
                .facts(SkillReport(Engine(EngineId("survival")), emptyMap()))

        facts(unsure) shouldBe null
        facts(Skills) shouldBe emptyMap()
    }

    test("a creator picks a reported value from the servers, unless the extension brings its own editor") {
        val reports = binder(BOARD_ARTIFACT) { reported(Skills) }

        fun CatalogAssembly.editors() =
            editorCatalog.presentationMaterials.filter { it.role == PresentationRole.INSPECTOR && it.subject == SKILL.template() }

        val picker = catalog(reports).editors().single()
        val input = picker.layout.element.shouldBeInstanceOf<PresentationElement.SearchInputWrapper>()
        val search = input.value
        search.provider shouldBe SearchProvider.createReported(type = SKILL)
        search.control.binding.bindingId.value shouldBe "configured_value"
        search.control.binding.path.segments shouldBe emptyList()

        val own =
            OwnedPresentation(
                origin = BOARD_ARTIFACT,
                descriptor =
                    PresentationDescriptor.of(
                        PresentationId(namespace = "skills", name = "own"),
                        BOARD_ARTIFACT.owner,
                        PresentationTarget.NamedWrapper(SKILL.namedTemplate()),
                        setOf(PresentationRole.INSPECTOR),
                        0,
                    ),
                provider =
                    object : PresentationProvider {
                        override fun build(binding: PresentationBuildBinding) =
                            PresentationBuildResult(PresentationNode.partial(nodeId = "own"), PresentationDependencies.partial())
                    },
            )
        catalog(reports, presentations = listOf(own)).editors().map { it.provider.name } shouldBe listOf("own")
    }

    test("a creator picks a value by the reported one it holds, above the editor of its fields") {
        val assembly = catalog(binder(BOARD_ARTIFACT) { reported(Skills) }, binder(OTHER_ARTIFACT) { choices(Rewards) })

        assembly.dynamics.failures shouldBe emptyList()
        val choice =
            assembly.dynamics.reported
                .choice(REWARD)
                .shouldNotBeNull()
        val reward = SkillReward(Skill("mining"), 60)
        choice.isKey shouldBe false
        choice.key(reward) shouldBe Skill("mining")
        choice.plain(Skill("mining")) shouldBe SkillReward(Skill("mining"), 1)
        choice.named(reward) shouldBe "mining 60"
        choice.written("mining 60") shouldBe reward
        choice.written("mining") shouldBe null
        choice.continued("mining") { listOf(SkillFacts(70)) } shouldBe listOf(SkillReward(Skill("mining"), 70))
        choice.describe(reward, SkillFacts(70)) shouldBe "10 levels to go"

        val layout =
            assembly.editorCatalog.presentationMaterials
                .single { it.role == PresentationRole.INSPECTOR && it.subject == REWARD.template() }
                .layout
        val rows =
            layout.element
                .shouldBeInstanceOf<PresentationElement.ChildrenWrapper>()
                .value
                .shouldBeInstanceOf<ChildrenElement.ColumnWrapper>()
                .value.children
        rows.size shouldBe 2
        val picker = rows.first().shouldBeInstanceOf<AxisChild.FixedWrapper>().value
        picker.element
            .shouldBeInstanceOf<PresentationElement.SearchInputWrapper>()
            .value.provider shouldBe SearchProvider.createReported(type = REWARD)
    }

    test("choices need a report and the artifact that declares their type") {
        assemble(binder(OTHER_ARTIFACT) { choices(Rewards) }).codes() shouldBe listOf(OTHER_ARTIFACT to "choices_unknown_reported")
        assemble(
            binder(BOARD_ARTIFACT) {
                reported(Skills)
                choices(Rewards)
            },
        ).codes() shouldBe listOf(BOARD_ARTIFACT to "choices_foreign_type")
        assemble(
            binder(BOARD_ARTIFACT) { reported(Skills) },
            binder(OTHER_ARTIFACT) {
                choices(Rewards)
                choices(Rewards)
            },
        ).codes() shouldBe listOf(OTHER_ARTIFACT to "duplicate_choices")
    }

    test("a limit that only warns does not block") {
        val dynamics =
            assemble(
                binder(BOARD_ARTIFACT) {
                    reported(Skills)
                    warns(SkillReward::class, Skills, SkillReward::skill, SkillReward::level) { reward, facts ->
                        "the last one".takeIf { reward.level == facts.highest }
                    }
                },
            )

        val limit = dynamics.reported.limits(REWARD).single()
        limit.blocks shouldBe false
        limit.field shouldBe "level"
        limit.problem(SkillReward(Skill("mining"), 50), SkillFacts(50)) shouldBe "the last one"
    }

    test("only the artifact that declares a type says what reports it") {
        val dynamics = assemble(binder(OTHER_ARTIFACT) { reported(Skills) })

        dynamics.codes() shouldBe listOf(OTHER_ARTIFACT to "reported_foreign_type")
        dynamics.reported.concerns(SKILL) shouldBe false
    }

    test("the first report of a type stays, and a limit on one nobody registered is dropped") {
        val dynamics =
            assemble(
                binder(BOARD_ARTIFACT) {
                    reported(Skills)
                    reported(MoreSkills)
                    fits(SkillReward::class, MoreSkills, SkillReward::skill) { _, _ -> "never asked" }
                },
            )

        dynamics.codes() shouldBe listOf(BOARD_ARTIFACT to "duplicate_reported", BOARD_ARTIFACT to "limit_unknown_reported")
        dynamics.reported.key(SKILL).shouldNotBeNull()
        dynamics.reported.limits(REWARD) shouldBe emptyList()
    }

    test("a report of a type that no artifact declares is refused") {
        val undeclared =
            Reported(String::class, SkillReport::class, SkillFacts::class, "name", { name: String -> name }, { emptyMap() })

        assemble(binder(BOARD_ARTIFACT) { reported(undeclared) }).codes() shouldBe
            listOf(BOARD_ARTIFACT to "reported_unknown_type")
    }
}

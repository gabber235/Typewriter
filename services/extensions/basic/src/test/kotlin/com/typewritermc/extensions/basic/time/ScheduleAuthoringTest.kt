package com.typewritermc.extensions.basic.time

import com.typewritermc.presentation.DefaultPresentationRuntime
import com.typewritermc.presentation.PresentationBuildBinding
import com.typewritermc.presentation.PresentationProvider
import com.typewritermc.presentation.allNodes
import com.typewritermc.presentation.presentationTemplate
import com.typewritermc.time.RecurrenceDefinition
import com.typewritermc.time.TimeZone
import com.typewritermc.time.TimeZoneDefinition
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.DefaultCheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.collections.shouldHaveSize
import io.kotest.matchers.shouldBe
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.presentation.SearchProvider
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.NamedTypeUse
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

/** What the editor asks and offers agrees with what a schedule accepts, so a creator who follows it can publish. */
val ScheduleAuthoringTest by testSuite {
    val runtime = DefaultPresentationRuntime()
    val catalog =
        DefaultCheckedCatalog(
            CatalogGeneration(value = "schedule fields"),
            StandardTypes.definitions +
                listOf(RecurrenceDefinition, FixedIntervalDefinition, CronDefinition, TimeZoneDefinition).map { it.definition },
        )

    fun PresentationProvider.controls(type: NamedTypeUse): List<PresentationElement> {
        val checked = (catalog.resolve(type.use) as Resolution.Ready).value
        return build(PresentationBuildBinding(checked.presentationTemplate(), PresentationRole.INSPECTOR)).layout.allNodes().mapNotNull {
            it.element
        }
    }

    test("the example in an empty cron field is a schedule that runs") {
        val field =
            ScheduleAuthoring_cronView_Provider(runtime)
                .controls(CronDefinition.use)
                .filterIsInstance<PresentationElement.TextInputWrapper>()
                .single()
                .value
        val example = field.content?.placeholder.text()

        Cron(example, TimeZone.UTC).expression shouldBe example
    }

    test("the interval field takes exactly what an interval accepts") {
        val options =
            ScheduleAuthoring_intervalView_Provider(runtime)
                .controls(FixedIntervalDefinition.use)
                .filterIsInstance<PresentationElement.DurationInputWrapper>()
                .single()
                .value.options
        val (shortest, longest) = options?.minimum.duration() to options?.maximum.duration()

        listOf(shortest, longest).map { FixedInterval(it).every } shouldBe listOf(shortest, longest)
        for (refused in listOf(shortest - 1.milliseconds, longest + 1.milliseconds)) {
            shouldThrow<IllegalArgumentException> { FixedInterval(refused) }
        }
    }

    test("every zone on offer is one a schedule accepts, also the older names") {
        val search =
            ScheduleAuthoring_zoneView_Provider(runtime)
                .controls(TimeZoneDefinition.use)
                .filterIsInstance<PresentationElement.SearchInputWrapper>()
                .single()
                .value
        val offered = search.provider.staticValues()

        offered.map { TimeZone(it).id } shouldBe offered
        offered.toSet() shouldHaveSize offered.size
        offered shouldContainAll listOf("UTC", "Europe/Amsterdam", "America/Argentina/Buenos_Aires", "US/Pacific", "Etc/GMT+5")
        // Only a zone from the list can be chosen, so nothing typed becomes a zone that cannot be published.
        search.customValue shouldBe null
    }
}

private fun ExpressionNode?.literal(): DataValue = (this as ExpressionNode.LiteralWrapper).value

private fun ExpressionNode?.text(): String = (literal() as DataValue.StringValueWrapper).value

private fun ExpressionNode?.duration(): Duration =
    (literal() as DataValue.DurationWrapper)
        .value.value.milliseconds.milliseconds

/** The texts a search offers from its own list, below whatever ranks or limits it. */
private fun SearchProvider.staticValues(): List<String> =
    when (this) {
        is SearchProvider.StaticValuesWrapper -> (value.values as ExpressionNode.CallWrapper).value.arguments.map { it.text() }
        is SearchProvider.RankWrapper -> value.child.staticValues()
        is SearchProvider.LimitWrapper -> value.child.staticValues()
        else -> error("Expected a list of zones, found $this.")
    }

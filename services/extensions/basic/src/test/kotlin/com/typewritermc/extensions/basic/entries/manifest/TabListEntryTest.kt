package com.typewritermc.extensions.basic.entries.manifest

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.minecraft.player.HasTabList
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.engine.minecraft.text.RichTextDefinition
import com.typewritermc.engine.minecraft.text.RichTextNativeBindingFactory
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.priorities
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.stored.AddedEventShape
import com.typewritermc.stored.ChangedEventShape
import com.typewritermc.stored.RemovedEventShape
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.typeOf

/** Someone who keeps the texts they were shown around the list of players. */
private class Reader :
    HasTabList,
    RuleProvider {
    val seen = CopyOnWriteArrayList<Pair<String, String>>()

    override suspend fun showTabList(
        header: RichText,
        footer: RichText,
    ) {
        seen += header.text to footer.text
    }

    override val id = "test.reader"
    override val inputs = listOf(RuleInput("protagonist", typeOf<Protagonist>()))
    override val result = typeOf<Reader>()
    override val effectful = true

    override fun peek(values: List<Any?>) = RuleAnswer.Ready(this)

    override suspend fun resolve(values: List<Any?>): Reader = this
}

private fun tabList(
    name: String,
    during: String = "true",
): PublishedResource =
    PublishedResource(
        name,
        TabListEntryDefinition.id.use(),
        TabListEntry(
            page = Ref(ResourceId("manifest")),
            name = name,
            placement = GraphPlacement(),
            during = Var.Computed(formula(during)),
            header = Var.Value(RichText("The $name")),
            footer = Var.Value(RichText("Bye $name")),
        ),
    )

val TabListEntryTest by testSuite {
    val catalog =
        FixtureCatalog(
            types = listOf(TabListEntryDefinition, RichTextDefinition),
            bindings = listOf(TabListEntryNativeBindingFactory, RichTextNativeBindingFactory),
        )

    test("a player reads every text of the most important tab list in force, and moves to the next one in one step") {
        val reader = Reader()
        EventHarness(
            reader,
            ShownTabListEntryShownFieldsLiveShape(),
            AddedShownTabListEntryShownFields_showHandler(),
            ChangedShownTabListEntryShownFields_showHandler(),
            RemovedShownTabListEntryShownFields_showHandler(),
            AddedEventShape(),
            ChangedEventShape(),
            RemovedEventShape(),
        ).use { events ->
            suspend fun publish(vararg lists: PublishedResource) {
                events.publish(
                    FormulaPublication(*lists, *priorities("lobby" to 1, "war" to 5, "never" to 9), catalog = catalog).content(),
                )
                repeat(3) { events.tick() }
            }
            publish(tabList("lobby"), tabList("war"), tabList("never", during = "false"))
            publish(tabList("lobby"), tabList("war", during = "false"), tabList("never", during = "false"))

            reader.seen shouldContainExactly listOf("The war" to "Bye war", "The lobby" to "Bye lobby")
        }
    }
}

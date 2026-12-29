package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.patch
import com.typewritermc.configuration.default
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.configurations.ConfigurationSet
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.Configurations
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.discovery.RuleBlock
import com.typewritermc.engine.events.testing.ChainRun
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.LivePlayers
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.links
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.string.shouldContain

/** A simple message action sends its message to the player the chain runs for and goes on through its links. */
val SimpleMessageActionEntryTest by testSuite {
    fun basic(rules: RuleBlock = MessageAuthoring.rules) =
        FixtureCatalog(
            types = listOf(SimpleMessageActionEntryDefinition, MessageStyleDefinition),
            bindings = listOf(SimpleMessageActionEntryNativeBindingFactory, MessageStyleNativeBindingFactory),
            uses = mapOf("style" to MessageAuthoring.style),
            rules = listOf(rules),
        )

    fun action() =
        PublishedResource(
            ChainRun.ACTION,
            SimpleMessageActionEntryDefinition.id.use(),
            SimpleMessageActionEntry(
                Ref(ResourceId("sequence")),
                ChainRun.ACTION,
                GraphPlacement(),
                triggers = links(listOf("next")),
                message = Var.Value("Welcome"),
            ),
        )

    suspend fun send(
        expected: String,
        vararg settings: PublishedResource,
    ) {
        val alex = protagonist("alex")
        val players = LivePlayers(alex)
        ChainRun(
            action(),
            listOf("next"),
            basic(),
            players,
            TriggeredSimpleMessageActionEntry_sendHandler(),
            resources = settings.toList(),
        ).use {
            it.run() shouldContainExactly
                listOf("next")
        }

        players.lines(alex) shouldContainExactly listOf(expected)
    }

    fun section(vararg ids: String) =
        PublishedResource(
            "settings",
            ConfigurationsDefinition.typeUse,
            Configurations(
                ids.map {
                    Ref(ResourceId(it))
                },
            ),
        )

    test("an invalid default formatter is diagnosed before any player triggers the action") {
        val invalid =
            MessageStyleDefinition.rules {
                prefix { default("") }
                format { default(Formula("prefix + unknownName")) }
            }
        val content = FormulaPublication(action(), section(), catalog = basic(invalid)).content()
        EventHarness().use { events ->
            val failure = shouldThrow<IllegalArgumentException> { events.publish(content) }
            failure.message shouldContain "format"
            failure.message shouldContain "unknownName"
        }
    }

    test("without overrides a simple message sends once and continues once") {
        send("Welcome", section())
    }

    test("the default formatter reads the prefix for each player in one publication") {
        val style = MessageStyleDefinition
        val personal =
            ConfigurationSet(
                Ref(ResourceId("settings")),
                "Personal",
                ConfigurationScope.Realm,
                style.patch { prefix(Var.Computed(Formula("protagonist.principal.id + \" \""))) },
            )
        val subjects = setOf(protagonist("first"), protagonist("second"))
        val players = LivePlayers(*subjects.toTypedArray())
        val settings = listOf(section("personal"), PublishedResource("personal", ConfigurationSetDefinition.of(style).typeUse, personal))
        ChainRun(
            action(),
            listOf("next"),
            basic(),
            players,
            TriggeredSimpleMessageActionEntry_sendHandler(),
            resources = settings,
            held = subjects,
        ).use { chain ->
            for (subject in subjects) {
                chain.run(subject) shouldContainExactly listOf("next")
                players.lines(subject) shouldContainExactly listOf("${subject.principal.id} Welcome")
            }
        }
    }

    test("an entry formatter receives the realm prefix and the message before the chain continues") {
        val style = MessageStyleDefinition
        val base = ConfigurationSet(Ref(ResourceId("settings")), "Base", ConfigurationScope.Realm, style.patch { prefix("Dragon") })
        val local =
            ConfigurationSet(
                Ref(ResourceId("settings")),
                "Greeting",
                ConfigurationScope.Targeted(setOf(Ref(ResourceId(ChainRun.ACTION)))),
                style.patch { format(Formula("message + \" from \" + prefix")) },
            )
        send(
            "Welcome from Dragon",
            section("base", "greeting"),
            PublishedResource("base", ConfigurationSetDefinition.of(style).typeUse, base),
            PublishedResource("greeting", ConfigurationSetDefinition.of(style).typeUse, local),
        )
    }
}

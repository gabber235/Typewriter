package com.typewritermc.extensions.basic.events

import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.minecraft.player.HasOwnWorld
import com.typewritermc.engine.minecraft.player.OwnWalkSpeed
import com.typewritermc.engine.minecraft.player.OwnWalkSpeedDefinition
import com.typewritermc.engine.minecraft.player.OwnWalkSpeedGeneratedLiveReader
import com.typewritermc.engine.minecraft.player.OwnWalkSpeedLiveShape
import com.typewritermc.engine.minecraft.player.OwnWalkSpeedNativeBindingFactory
import com.typewritermc.engine.minecraft.player.OwnWeatherDefinition
import com.typewritermc.engine.minecraft.player.OwnWeatherGeneratedLiveReader
import com.typewritermc.engine.minecraft.player.OwnWeatherNativeBindingFactory
import com.typewritermc.engine.minecraft.player.PlayerWalkSpeed
import com.typewritermc.engine.minecraft.player.PlayerWalkSpeedDefinition
import com.typewritermc.engine.minecraft.player.PlayerWalkSpeedFields
import com.typewritermc.engine.minecraft.player.PlayerWalkSpeedNativeBindingFactory
import com.typewritermc.engine.minecraft.player.PlayerWeather
import com.typewritermc.engine.minecraft.player.PlayerWeatherDefinition
import com.typewritermc.engine.minecraft.player.PlayerWeatherFields
import com.typewritermc.engine.minecraft.player.PlayerWeatherNativeBindingFactory
import com.typewritermc.engine.minecraft.player.Weather
import com.typewritermc.engine.minecraft.player.WeatherDefinition
import com.typewritermc.engine.minecraft.player.WeatherNativeBindingFactory
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.TestClock
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.override
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.Param
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.formula.OneValue
import com.typewritermc.formula.Var
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.live.ShownHere
import com.typewritermc.stored.Added
import com.typewritermc.stored.AddedEventShape
import com.typewritermc.stored.Changed
import com.typewritermc.stored.ChangedEventShape
import com.typewritermc.stored.RemovedEventShape
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.types.floatScalar
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import skirout.editor.v1.type_catalog.FloatWidth
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.KClass
import kotlin.reflect.typeOf
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/** Someone who keeps the weather they were shown, where null is their own again. */
private class Watcher :
    HasOwnWorld,
    RuleProvider {
    val seen = CopyOnWriteArrayList<Weather?>()
    val walked = CopyOnWriteArrayList<Double?>()

    override suspend fun showWeather(weather: Weather?) {
        seen += weather
    }

    override suspend fun showTime(ticks: Int?) = Unit

    override suspend fun walkAt(speed: Double?) {
        walked += speed
    }

    override val id = "test.watcher"
    override val inputs = listOf(RuleInput("protagonist", typeOf<Protagonist>()))
    override val result = typeOf<Watcher>()
    override val effectful = true

    override fun peek(values: List<Any?>) = RuleAnswer.Ready(this)

    override suspend fun resolve(values: List<Any?>): Watcher = this
}

/** The weather of the whole server, as KSP generates it for a handler on it. */
private class WeatherHereShape : LiveShape<ShownHere<PlayerWeather, Weather>> {
    override val type = typeOf<ShownHere<PlayerWeather, Weather>>()
    override val declaration = "e1f0000000000000000000000000b005"
    override val inputs = listOf(RuleInput("engine", typeOf<Engine>()))

    override fun key(value: ShownHere<PlayerWeather, Weather>) =
        LiveKey<ShownHere<PlayerWeather, Weather>>(declaration, mapOf("engine" to value.engine))
}

/** A player sees what overrides make of a thing of the game. */
val ShownWorldTest by testSuite {
    val catalog =
        FixtureCatalog(
            types = listOf(WeatherDefinition, OwnWeatherDefinition, PlayerWeatherDefinition),
            bindings = listOf(WeatherNativeBindingFactory, OwnWeatherNativeBindingFactory, PlayerWeatherNativeBindingFactory),
            functions = OwnWeatherGeneratedLiveReader().functions,
        )
    val weather =
        PublishedResource("weather", PlayerWeatherDefinition.id.use(), PlayerWeather(), export = PlayerWeatherFields.holds.path)
    val rain = override("storm", "weather", WeatherDefinition.id.use(), formula("Rain"))
    val sun = override("festival", "weather", WeatherDefinition.id.use(), formula("Clear"))

    class Watching : AutoCloseable {
        private val watcher = Watcher()
        val seen: List<Weather?> get() = watcher.seen
        val clock = TestClock()
        val events =
            EventHarness(
                watcher,
                ShownPlayerWeatherWeatherLiveShape(),
                AddedShownPlayerWeatherWeather_weatherHandler(),
                ChangedShownPlayerWeatherWeather_weatherHandler(),
                RemovedShownPlayerWeatherWeather_weatherHandler(),
                AddedEventShape(),
                ChangedEventShape(),
                RemovedEventShape(),
                clock = clock,
            )

        suspend fun publish(vararg overrides: PublishedResource) {
            events.publish(FormulaPublication(weather, *overrides, catalog = catalog).content())
            repeat(3) { events.tick() }
        }

        override fun close() = events.close()
    }

    test("the next override takes over without the player's own weather in between, which is back half a second after the last") {
        Watching().use { watching ->
            watching.publish(rain)
            watching.publish()
            watching.seen shouldContainExactly listOf(Weather.Rain)

            watching.publish(sun)
            watching.seen shouldContainExactly listOf(Weather.Rain, Weather.Clear)

            watching.publish()
            watching.seen shouldContainExactly listOf(Weather.Rain, Weather.Clear)
            watching.clock += 500.milliseconds
            withContext(Dispatchers.Default) {
                withTimeout(10.seconds) { while (watching.seen.size < 3) delay(10.milliseconds) }
            }
            watching.seen shouldContainExactly listOf(Weather.Rain, Weather.Clear, null)
        }
    }

    test("a player who comes back is shown it again") {
        Watching().use { watching ->
            val alex = protagonist("alex")
            watching.publish(rain)
            watching.events.leave(alex)
            repeat(3) { watching.events.tick() }
            watching.events.join(alex)
            repeat(3) { watching.events.tick() }

            watching.seen.last() shouldBe Weather.Rain
            watching.seen.count { it == Weather.Rain } shouldBe 2
        }
    }

    test("who is shown a walk speed keeps it when their own changes") {
        val alex = protagonist("alex")
        val watcher = Watcher()
        val speeds =
            FixtureCatalog(
                types = listOf(OwnWalkSpeedDefinition, PlayerWalkSpeedDefinition),
                bindings = listOf(OwnWalkSpeedNativeBindingFactory, PlayerWalkSpeedNativeBindingFactory),
                functions = OwnWalkSpeedGeneratedLiveReader().functions,
            )
        val walkSpeed =
            PublishedResource("speed", PlayerWalkSpeedDefinition.id.use(), PlayerWalkSpeed(), export = PlayerWalkSpeedFields.holds.path)
        EventHarness(
            watcher,
            ShownPlayerWalkSpeedDoubleLiveShape(),
            OwnWalkSpeedLiveShape(),
            ChangedOwnWalkSpeed_keepHandler(),
            PlayerRespawn_keepHandler(),
            PlayerRespawnEventShape(),
            ChangedEventShape(),
        ).use { events ->
            events.publish(
                FormulaPublication(
                    walkSpeed,
                    override("mud", "speed", floatScalar(FloatWidth.SIXTY_FOUR).use, formula("0.05")),
                    catalog = speeds,
                ).content(),
            )
            val own = StoredSubscription(OwnWalkSpeedLiveShape().declaration)
            events.emit(Changed(own, alex, OwnWalkSpeed(alex, 0.1), OwnWalkSpeed(alex, 0.3)))
            repeat(3) { events.tick() }

            watcher.walked shouldContainExactly listOf(0.05)
        }
    }

    test("a thing of the game that no player has is told once for the server, also while nobody is here") {
        val everywhere =
            PublishedResource(
                "weather",
                PlayerWeatherDefinition.id.use(),
                PlayerWeather(keys = emptyList(), holds = OneValue(Var.Value(Weather.Clear))),
                export = PlayerWeatherFields.holds.path,
            )
        for (held in listOf(emptySet(), setOf(protagonist("alex"), protagonist("sam")))) {
            val told = CopyOnWriteArrayList<ShownHere<PlayerWeather, Weather>>()
            val handler =
                object : AfterHandler<Added<ShownHere<PlayerWeather, Weather>>> {
                    @Suppress("UNCHECKED_CAST")
                    override val event = Added::class as KClass<Added<ShownHere<PlayerWeather, Weather>>>
                    override val params = emptyList<Param>()
                    override val subscription =
                        HandlerSubscription.Object(StoredSubscription(WeatherHereShape().declaration))

                    override suspend fun run(
                        event: Added<ShownHere<PlayerWeather, Weather>>,
                        values: List<Any?>,
                    ) {
                        told += event.value
                    }
                }
            EventHarness(WeatherHereShape(), handler, AddedEventShape(), held = held).use { events ->
                events.publish(FormulaPublication(everywhere, catalog = catalog).content())
                repeat(3) { events.tick() }
                told.shouldBeEmpty()

                events.publish(FormulaPublication(everywhere, rain, catalog = catalog).content())
                repeat(3) { events.tick() }
                told shouldContainExactly listOf(ShownHere(events.engine, Weather.Rain))
            }
        }
    }
}

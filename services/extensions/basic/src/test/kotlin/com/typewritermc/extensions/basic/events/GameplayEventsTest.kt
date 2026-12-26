package com.typewritermc.extensions.basic.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.GENERATED_PROVIDER_INDEX_PATH
import com.typewritermc.discovery.GeneratedProviderIndex
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.engine.events.CancelableEventEntry
import com.typewritermc.engine.events.CancelableEventEntryDefinition
import com.typewritermc.engine.events.CancelableEvent_ruleHandler
import com.typewritermc.engine.events.Event_startHandler
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.minecraft.block.BlockState
import com.typewritermc.engine.minecraft.item.FoundItem
import com.typewritermc.engine.minecraft.item.Hands
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.key.BlockType
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.key.Recipe
import com.typewritermc.engine.minecraft.player.Hand
import com.typewritermc.engine.minecraft.space.BlockLocation
import com.typewritermc.engine.minecraft.space.Direction
import com.typewritermc.engine.minecraft.space.Position
import com.typewritermc.engine.minecraft.space.World
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.eventEntry
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.EnginePartDependencies
import com.typewritermc.events.EnginePartProvider
import com.typewritermc.events.Event
import com.typewritermc.events.EventContext
import com.typewritermc.events.EventShape
import com.typewritermc.events.Outcome
import com.typewritermc.formula.Var
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.type_catalog.TypeDefinitionId
import java.util.Collections
import kotlin.reflect.KClass

private val alex = protagonist("alex")
private val overworld = World("minecraft:overworld")
private val nether = World("minecraft:the_nether")
private val ore = BlockLocation(overworld, 3, -12, 7)
private val dock = Position(overworld, 0.5, 64.0, 0.5, 90f, 0f)
private val pier = dock.copy(x = 4.5)
private val fortress = dock.copy(world = nether)
private val stone = BlockState(BlockType("minecraft:stone"))
private val litFurnace = BlockState(BlockType("minecraft:furnace"), mapOf("lit" to "true"))
private val bread = found("bread")
private val pickaxe = Hands(main = found("iron_pickaxe"), off = null)
private val bareHands = Hands(main = null, off = null)

private fun found(
    type: String,
    amount: Int = 1,
) = FoundItem(MinecraftItem(ItemType.of(type), amount))

/** One event of the game: an occurrence [condition] picks out, and [others], which it does not. */
private class Case<E : Event>(
    val definition: TypeDefinitionId,
    val condition: String,
    val picked: E,
    vararg val others: E,
) {
    @Suppress("UNCHECKED_CAST")
    val event = picked::class as KClass<E>

    suspend fun startsItsChainOnlyWhenPicked() {
        val source = plainSource(event)
        val reached = StepsReached()
        EventHarness(source, shapeOf(event), Event_startHandler(), reached.handler, held = setOf(alex)).use { events ->
            source.open shouldBe false
            events.publish(FormulaPublication(entry(), saidEntry("reward", never), catalog = minecraft).content())
            source.keys.map { it.subject } shouldContainExactly listOf(alex)

            others.forEach { other ->
                source.fire(other)
                events.tick()
                events.tick()
                withClue(other) { reached.names.shouldBeEmpty() }
            }
            source.fire(picked)
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf("reward")
        }
    }

    suspend fun isDeniedOnlyWhenPicked() {
        val source = plainSource(event)
        EventHarness(source, shapeOf(event), CancelableEvent_ruleHandler(), held = setOf(alex)).use { events ->
            events.publish(FormulaPublication(guard(), catalog = minecraft).content())

            others.forEach { other -> withClue(other) { source.fire(other).shouldBeInstanceOf<Outcome.Allowed<*>>() } }
            source.fire(picked).shouldBeInstanceOf<Outcome.Denied<*>>()
        }
    }

    private fun entry(): PublishedResource =
        eventEntry<E>("on event", definition, Var.Computed(formula(condition)), next = listOf("reward"))

    private fun guard(): PublishedResource =
        PublishedResource(
            "guard",
            CancelableEventEntryDefinition.id.use(listOf(definition.use())),
            CancelableEventEntry<CancelableEvent>(
                page = Ref(ResourceId("sequence")),
                name = "guard",
                placement = GraphPlacement(),
                condition = Var.Computed(formula(condition)),
                cancel = Var.Value(true),
            ),
        )
}

private val never = Var.Value<Boolean, EventContext<Said>>(false)

private val CASES: List<Case<*>> =
    listOf(
        BlockBreak(alex, stone, ore, pickaxe).let {
            Case(
                BlockBreakDefinition.id,
                "event.block.type == minecraft.block.stone and event.location.y < 0 and " +
                    "event.hands?.main?.stack?.type == minecraft.item.iron_pickaxe",
                it,
                it.copy(block = litFurnace),
                it.copy(location = ore.copy(y = 12)),
                it.copy(hands = Hands(main = bread, off = null)),
                it.copy(hands = bareHands),
                it.copy(hands = null),
            )
        },
        BlockPlace(alex, litFurnace, ore, replaced = stone, against = ore.copy(y = -13), hand = Hand.Off, item = found("furnace")).let {
            Case(
                BlockPlaceDefinition.id,
                "event.hand == Off and event.replaced.type == minecraft.block.stone and event.against.y == -13",
                it,
                it.copy(hand = Hand.Main),
                it.copy(replaced = litFurnace),
                it.copy(against = ore),
            )
        },
        Case(
            ConsumeItemDefinition.id,
            "event.item?.stack?.type == minecraft.item.bread",
            ConsumeItem(alex, bread, Hand.Main),
            ConsumeItem(alex, found("apple"), Hand.Main),
            ConsumeItem(alex, item = null, Hand.Main),
        ),
        CraftItem(alex, bread, amount = 12, Recipe("minecraft:bread")).let {
            Case(
                CraftItemDefinition.id,
                "event.amount >= 10 and event.recipe == minecraft.recipe.bread",
                it,
                it.copy(amount = 1),
                it.copy(recipe = Recipe("mypack:bread")),
                it.copy(recipe = null),
            )
        },
        Case(
            DropItemDefinition.id,
            "event.item?.stack?.amount == 3",
            DropItem(alex, found("bread", amount = 3)),
            DropItem(alex, found("bread", amount = 1)),
        ),
        Case(PickupItemDefinition.id, "event.left > 0", PickupItem(alex, bread, left = 2), PickupItem(alex, bread, left = 0)),
        Case(
            FishDefinition.id,
            "event.caught?.stack?.type == minecraft.item.cod",
            Fish(alex, found("cod"), Hand.Main, pickaxe),
            Fish(alex, found("salmon"), Hand.Main, pickaxe),
        ),
        Case(
            InteractDefinition.id,
            "event.type == RightClick and event.sneaking and event.clicked == null",
            Interact(alex, InteractionType.RightClick, Hand.Main, clicked = null, dock, sneaking = true, pickaxe),
            Interact(alex, InteractionType.LeftClick, Hand.Main, clicked = null, dock, sneaking = true, pickaxe),
        ),
        InteractBlock(alex, InteractionType.RightClick, Hand.Main, litFurnace, ore, Direction.North, sneaking = false, pickaxe).let {
            Case(
                InteractBlockDefinition.id,
                "event.block.type == minecraft.block.furnace and event.side == North",
                it,
                it.copy(block = stone),
                it.copy(side = Direction.Up),
            )
        },
        Case(
            ChangeWorldDefinition.id,
            "event.to.world == minecraft.world.the_nether",
            ChangeWorld(alex, dock, fortress),
            ChangeWorld(alex, fortress, dock),
        ),
        Case(
            TeleportDefinition.id,
            "event.cause == EnderPearl",
            Teleport(alex, dock, pier, TeleportCause.EnderPearl),
            Teleport(alex, dock, pier, TeleportCause.Command),
        ),
        Case(
            PlayerRespawnDefinition.id,
            "event.reason == Death and event.place == Bed",
            PlayerRespawn(alex, dock, pier, RespawnReason.Death, RespawnPlace.Bed),
            PlayerRespawn(alex, dock, pier, RespawnReason.Death, RespawnPlace.WorldSpawn),
        ),
        PlayerMove(alex, dock, pier, ground = stone).let {
            Case(
                PlayerMoveDefinition.id,
                "event.to.x > event.from.x and event.ground?.type == minecraft.block.stone",
                it,
                it.copy(from = pier, to = dock),
                it.copy(ground = litFurnace),
                it.copy(ground = null),
            )
        },
    )

/** The types of the game and what formulas write out of them, such as `minecraft.block.stone`, as an engine loads them. */
private val minecraft by lazy {
    FixtureCatalog(
        generated(GeneratedProviderKind.Type),
        generated(GeneratedProviderKind.NativeBinding),
        dynamics = generated(GeneratedProviderKind.Dynamic),
    )
}

/** The shape code generation made of each event of the game. */
private val shapes: List<EventShape<*>> by lazy {
    val nothing =
        object : EnginePartDependencies {
            override fun <T : Any> get(type: KClass<T>): T = error("The shape of an event needs no $type.")
        }
    generated<EnginePartProvider>(GeneratedProviderKind.EnginePart)
        .filter { EventShape::class.java.isAssignableFrom(it.type.java) }
        .map { it.create(nothing) as EventShape<*> }
}

private fun shapeOf(event: KClass<out Event>): EventShape<*> = shapes.single { it.event == event }

/** Every event of the game reaches the shared entries over the types code generation declares, as on a Paper engine. */
val GameplayEventsTest by testSuite {
    for (case in CASES) {
        val name = case.event.simpleName

        test("$name starts an entry's chain only when the condition on its fields holds, and is only observed for such an entry") {
            case.startsItsChainOnlyWhenPicked()
        }

        if (case.picked is CancelableEvent) {
            test("$name is denied by a cancelling entry only when the condition on its fields holds") { case.isDeniedOnlyWhenPicked() }
        }
    }
}

private val ARTIFACTS = setOf("typewritermc:minecraft", "typewritermc:basic")

/** What code generation made of [kind] for the Minecraft capability and for what this extension shares between its engines. */
private inline fun <reified P : Any> generated(kind: GeneratedProviderKind): List<P> =
    Collections
        .list(requireNotNull(Thread.currentThread().contextClassLoader).getResources(GENERATED_PROVIDER_INDEX_PATH))
        .flatMap { index -> index.openStream().bufferedReader().use { GeneratedProviderIndex.parse(it.readText()) } }
        .distinct()
        .filter { it.kind == kind && it.artifact in ARTIFACTS && it.sourcePart != "enginePaper" }
        .map { row ->
            val provider = Class.forName(row.providerClass)
            (provider.fields.singleOrNull { it.name == "INSTANCE" }?.get(null) ?: provider.getConstructor().newInstance()) as P
        }

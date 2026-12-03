package com.typewritermc.entity.entries.activity

import com.typewritermc.core.entries.emptyRef
import com.typewritermc.core.utils.point.Position
import com.typewritermc.core.utils.point.World
import com.typewritermc.core.utils.point.distanceSquared
import com.typewritermc.engine.paper.entry.entity.ActivityContext
import com.typewritermc.engine.paper.entry.entity.EntityPathingCapabilities
import com.typewritermc.engine.paper.entry.entity.toProperty
import com.typewritermc.roadnetwork.gps.GPSEdge
import com.typewritermc.roadnetwork.pathfinding.pathetic.PathCalculationResult
import com.typewritermc.roadnetwork.pathfinding.pathetic.processors.NodeTypeProcessor
import com.typewritermc.roadnetwork.pathfinding.pathetic.processors.ObstructionProcessor
import com.typewritermc.roadnetwork.pathfinding.pathetic.processors.ReachabilityProcessor
import com.typewritermc.roadnetwork.pathfinding.pathetic.processors.cost.JumpAwareCostProcessor
import com.typewritermc.roadnetwork.pathfinding.pathetic.processors.cost.SpaceAwareCostProcessor
import de.bsommerfeld.pathetic.api.pathing.NeighborStrategies
import de.bsommerfeld.pathetic.api.pathing.configuration.PathfinderConfiguration
import de.bsommerfeld.pathetic.api.pathing.heuristic.HeuristicStrategies
import de.bsommerfeld.pathetic.api.pathing.heuristic.HeuristicWeights
import de.bsommerfeld.pathetic.api.provider.NavigationPoint
import de.bsommerfeld.pathetic.api.provider.NavigationPointProvider
import de.bsommerfeld.pathetic.api.wrapper.PathPosition
import de.bsommerfeld.pathetic.bukkit.context.BukkitEnvironmentContext
import de.bsommerfeld.pathetic.engine.factory.AStarPathfinderFactory
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.booleans.shouldBeFalse
import io.kotest.matchers.booleans.shouldBeTrue
import io.kotest.matchers.ints.shouldBeLessThanOrEqual
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeout
import org.bukkit.Location
import org.bukkit.Material
import org.bukkit.block.data.BlockData
import org.bukkit.block.data.type.TrapDoor
import org.bukkit.util.BoundingBox
import org.mockbukkit.mockbukkit.MockBukkit
import org.mockbukkit.mockbukkit.block.BlockMock
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.core.qualifier.named
import org.koin.dsl.module
import org.mockbukkit.mockbukkit.world.WorldMock
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.sqrt
import kotlin.time.Duration.Companion.seconds

private const val WALKING_SPEED = 0.2085f
private const val TICK_LIMIT = 400
private const val TELEPORT_DISTANCE = 0.5
private const val STALLED_TICK_DISTANCE = WALKING_SPEED * 0.25
private const val LONGEST_ALLOWED_STALL_TICKS = 5

private typealias BlockPos = Triple<Int, Int, Int>

private class BlockSpec(
    val type: Material,
    val boxes: List<BoundingBox>,
    val data: () -> BlockData = { mockk(relaxed = true) },
)

private val fullBlock = BlockSpec(Material.STONE, listOf(BoundingBox(0.0, 0.0, 0.0, 1.0, 1.0, 1.0)))
private val bottomSlab = BlockSpec(Material.OAK_SLAB, listOf(BoundingBox(0.0, 0.0, 0.0, 1.0, 0.5, 1.0)))
private val carpet = BlockSpec(Material.WHITE_CARPET, listOf(BoundingBox(0.0, 0.0, 0.0, 1.0, 0.0625, 1.0)))
private val stairsRisingEast = BlockSpec(
    Material.OAK_STAIRS,
    listOf(BoundingBox(0.0, 0.0, 0.0, 1.0, 0.5, 1.0), BoundingBox(0.5, 0.5, 0.0, 1.0, 1.0, 1.0)),
)
private val fenceAlongZ = BlockSpec(Material.OAK_FENCE, listOf(BoundingBox(0.375, 0.0, 0.0, 0.625, 1.5, 1.0)))
private val openTrapdoorOnWestSide = BlockSpec(
    Material.OAK_TRAPDOOR,
    listOf(BoundingBox(0.0, 0.0, 0.0, 0.1875, 1.0, 1.0)),
) { mockk<TrapDoor>(relaxed = true) { every { isOpen } returns true } }

/** A world whose blocks come from [blocks], because MockBukkit blocks have no collision shape. */
private class ShapedWorld(private val blocks: Map<BlockPos, BlockSpec>) : WorldMock() {
    private val cache = ConcurrentHashMap<BlockPos, BlockMock>()

    override fun getBlockAt(x: Int, y: Int, z: Int): BlockMock = cache.getOrPut(BlockPos(x, y, z)) {
        val spec = blocks[BlockPos(x, y, z)]
        val data = spec?.data?.invoke() ?: mockk(relaxed = true)
        mockk(relaxed = true) {
            every { this@mockk.x } returns x
            every { this@mockk.y } returns y
            every { this@mockk.z } returns z
            every { world } returns this@ShapedWorld
            every { type } returns (spec?.type ?: Material.AIR)
            every { blockData } returns data
            every { isSolid } returns (spec != null)
            every { isLiquid } returns false
            every { isPassable } returns (spec == null)
            every { collisionShape.boundingBoxes } returns spec?.boxes.orEmpty()
        }
    }

    override fun getBlockAt(location: Location): BlockMock =
        getBlockAt(location.blockX, location.blockY, location.blockZ)
}

private class WalkOutcome(val reachedEnd: Boolean, val teleported: Boolean, val longestStallTicks: Int)

class WalkingNavigationSpec : FunSpec({
    fun floor(): Map<BlockPos, BlockSpec> =
        (-2..9).flatMap { x -> (-2..9).map { z -> BlockPos(x, 63, z) to fullBlock } }.toMap()

    fun column(x: Int, z: Int, spec: BlockSpec = fullBlock) =
        listOf(BlockPos(x, 64, z) to spec, BlockPos(x, 65, z) to spec)

    fun findPath(world: ShapedWorld, start: Position, end: Position, capabilities: EntityPathingCapabilities):
            PathCalculationResult {
        val configuration = PathfinderConfiguration.builder()
            .provider(NavigationPointProvider { _, _ -> NavigationPoint { true } })
            .heuristicWeights(HeuristicWeights.create(1.0, 0.4, 4.0, 1.2))
            .heuristicStrategy(HeuristicStrategies.LINEAR)
            .neighborStrategy(NeighborStrategies.DIAGONAL_3D)
            .maxLength(64)
            .fallback(true)
            .async(false)
            .validationProcessors(
                listOf(
                    NodeTypeProcessor(capabilities),
                    ObstructionProcessor(capabilities),
                    ReachabilityProcessor(capabilities),
                )
            )
            .costProcessor(
                listOf(
                    SpaceAwareCostProcessor(entityHeight = capabilities.height),
                    JumpAwareCostProcessor(capabilities),
                )
            )
            .build()

        val result = AStarPathfinderFactory().createPathfinder(configuration)
            .findPath(
                PathPosition(start.x, start.y, start.z),
                PathPosition(end.x, end.y, end.z),
                BukkitEnvironmentContext(world),
            )
            .resultBlocking()
        if (!result.successful()) return PathCalculationResult.Failure

        val length = result.path.length().toDouble()
        return PathCalculationResult.Success(result.path, start.world, length, length, false)
    }

    suspend fun walk(blocks: Map<BlockPos, BlockSpec>, from: BlockPos, to: BlockPos): WalkOutcome {
        val bukkitWorld = ShapedWorld(blocks)
        MockBukkit.getMock()!!.addWorld(bukkitWorld)
        val world = World(bukkitWorld.uid.toString())

        fun standingOn(block: BlockPos) =
            Position(world, block.first + 0.5, block.second.toDouble(), block.third + 0.5)

        val edge = GPSEdge(standingOn(from), standingOn(to), 1.0, 1.0)
        val pathFound = CompletableDeferred<PathCalculationResult>()
        val walking = NavigationActivityTaskState.Walking(
            emptyRef(),
            edge,
            edge.start.toProperty(),
            WALKING_SPEED,
            findPath = { start, capabilities ->
                findPath(bukkitWorld, start, edge.end, capabilities).also { pathFound.complete(it) }
            },
        )
        val context = mockk<ActivityContext>(relaxed = true)

        walking.tick(context)
        withTimeout(10.seconds) { pathFound.await() }.shouldBeInstanceOfSuccess()
        delay(50)

        var teleported = false
        var stallTicks = 0
        var longestStallTicks = 0
        repeat(TICK_LIMIT) {
            if (walking.isComplete()) return WalkOutcome(reachedEnd = true, teleported, longestStallTicks)
            val before = walking.position()
            walking.tick(context)
            val after = walking.position()
            if (hypot(after.x - before.x, after.z - before.z) > TELEPORT_DISTANCE) teleported = true

            val moved = sqrt((after.distanceSquared(before) ?: 0.0))
            stallTicks = if (moved < STALLED_TICK_DISTANCE) stallTicks + 1 else 0
            longestStallTicks = max(longestStallTicks, stallTicks)
        }
        return WalkOutcome(walking.isComplete(), teleported, longestStallTicks)
    }

    fun WalkOutcome.shouldHaveWalkedToTheEnd() {
        teleported.shouldBeFalse()
        reachedEnd.shouldBeTrue()
        longestStallTicks shouldBeLessThanOrEqual LONGEST_ALLOWED_STALL_TICKS
    }

    beforeTest {
        MockBukkit.mock()
        startKoin {
            modules(module { factory<Boolean>(named("isEnabled")) { true } })
        }
    }

    afterTest {
        stopKoin()
        MockBukkit.unmock()
    }

    test("walks across open ground") {
        walk(floor(), BlockPos(0, 64, 0), BlockPos(6, 64, 4)).shouldHaveWalkedToTheEnd()
    }

    test("turns into a corridor past a pillar with an open trapdoor on its side") {
        val pillarWall = (2..6).flatMap { z -> column(2, z) }
        val oppositeWall = (2..6).flatMap { z -> column(4, z) }
        val trapdoors = column(3, 2, openTrapdoorOnWestSide)
        val blocks = floor() + pillarWall + oppositeWall + trapdoors

        walk(blocks, BlockPos(0, 64, 0), BlockPos(3, 64, 6)).shouldHaveWalkedToTheEnd()
        walk(blocks, BlockPos(3, 64, 6), BlockPos(0, 64, 0)).shouldHaveWalkedToTheEnd()
    }

    test("walks around the end of a fence") {
        val fence = (0..4).map { z -> BlockPos(3, 64, z) to fenceAlongZ }
        val blocks = floor() + fence

        walk(blocks, BlockPos(1, 64, 1), BlockPos(5, 64, 1)).shouldHaveWalkedToTheEnd()
    }

    test("climbs stairs behind a carpet") {
        val platform = (4..7).flatMap { x -> (-1..1).map { z -> BlockPos(x, 64, z) to fullBlock } }
        val steps = (-1..1).flatMap { z ->
            listOf(BlockPos(2, 64, z) to carpet, BlockPos(3, 64, z) to stairsRisingEast)
        }
        val blocks = floor() + platform + steps

        walk(blocks, BlockPos(0, 64, 0), BlockPos(7, 65, 0)).shouldHaveWalkedToTheEnd()
        walk(blocks, BlockPos(7, 65, 0), BlockPos(0, 64, 0)).shouldHaveWalkedToTheEnd()
    }

    test("climbs a slab and then a full block") {
        val platform = (4..7).flatMap { x -> (-1..1).map { z -> BlockPos(x, 64, z) to fullBlock } }
        val steps = (-1..1).map { z -> BlockPos(3, 64, z) to bottomSlab }
        val blocks = floor() + platform + steps

        walk(blocks, BlockPos(0, 64, 0), BlockPos(7, 65, 0)).shouldHaveWalkedToTheEnd()
    }

    test("steps from a carpet onto a slab") {
        val steps = (-1..1).flatMap { z ->
            listOf(BlockPos(2, 64, z) to carpet) + (3..6).map { x -> BlockPos(x, 64, z) to bottomSlab }
        }
        val blocks = floor() + steps

        walk(blocks, BlockPos(0, 64, 0), BlockPos(6, 65, 0)).shouldHaveWalkedToTheEnd()
    }

    test("jumps onto a block one higher") {
        val platform = (3..6).flatMap { x -> (-1..1).map { z -> BlockPos(x, 64, z) to fullBlock } }
        val blocks = floor() + platform

        walk(blocks, BlockPos(0, 64, 0), BlockPos(6, 65, 0)).shouldHaveWalkedToTheEnd()
    }
})

private fun PathCalculationResult.shouldBeInstanceOfSuccess() {
    (this is PathCalculationResult.Success).shouldBeTrue()
}

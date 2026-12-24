package com.typewritermc.realm.storage

import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.stored.Committed
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Settable
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteRun
import com.typewritermc.testing.routes.FillWallet
import com.typewritermc.testing.routes.FixtureEarnings
import com.typewritermc.testing.routes.FixtureJob
import com.typewritermc.testing.routes.FixtureWage
import com.typewritermc.testing.routes.FixtureWallet
import com.typewritermc.testing.routes.Glow
import com.typewritermc.testing.routes.PromiseWage
import com.typewritermc.testing.routes.StartJob
import com.typewritermc.testing.routes.StopJob
import com.typewritermc.testing.routes.fixtureEarnings
import com.typewritermc.testing.routes.fixtureGlow
import com.typewritermc.testing.routes.fixtureJob
import com.typewritermc.testing.routes.fixtureWage
import com.typewritermc.testing.routes.fixtureWallet
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import skirout.editor.v1.type_catalog.DataValue
import java.time.Clock
import java.time.InstantSource
import java.time.ZoneOffset
import kotlin.time.Duration
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant
import kotlin.time.TestTimeSource
import kotlin.time.asClock
import kotlin.time.toJavaInstant

private val WORKER = Protagonist(PrincipalId("minecraft", "worker"))

/** A realm whose players have jobs that end by themselves, while no engine runs. */
private class Workshop(
    private val lease: RealmCatalogLease,
    val store: StoredRepository,
) : AutoCloseable {
    /** Passes only when the test adds to it. */
    val time = TestTimeSource()
    private val moments = time.asClock(Instant.parse("2026-12-24T18:00:00Z"))
    val clock: Clock = InstantSource { moments.now().toJavaInstant() }.withZone(ZoneOffset.UTC)
    private val codec = StoredCodec(lease.checked, lease.nativeBindings)
    private var runtime = start()
    private var writes = 0L

    fun start() = StoredRuleRuntime(store, lease, clock = clock).also { it.install("publication") }

    fun restart() {
        runtime.close()
        runtime = start()
    }

    fun ownerOf(player: Protagonist) = codec.encode(player).ownerKey()

    fun inside(passed: Duration): Instant = clock.evaluationTime() + passed

    fun commit(write: Any) {
        val call = if (write is Write) codec.encode(write) else codec.encode(write as GuardedWrite)
        val owners = codec.identities(call).map { it.ownerKey() }.associateWith { store.admit(it) }
        val view = store.view("publication", owners)
        view.execute(codec, call, WriteRun("write:${++writes}", clock.instant()))
        store.commit(StoredSubmission("engine", writes), view.result()) shouldBe StoredCommit.Decided(Committed)
    }

    suspend fun drain(runtime: StoredRuleRuntime = this.runtime) = withTimeout(30_000) { while (runtime.step()) Unit }

    suspend fun after(passed: Duration) {
        time += passed
        drain()
    }

    /** The work of every deadline that passed, admitted but not run. */
    fun admitted(): List<StoredWork> {
        store.admitDeadlines(setOf(codec.wire(fixtureJob(WORKER).place).address().dueSubscription), clock.instant(), 10)
        return store.work(10).filter { it.deadline != null }
    }

    fun <T : Stored> held(place: Settable<T>): Stored? =
        store.get(codec.wire(place.place).address())?.let { codec.record(DataValue.serializer.fromJson(it)) }

    fun earned(player: Protagonist = WORKER): Int = (held(fixtureEarnings(player)) as FixtureEarnings?)?.total ?: 0

    fun job(player: Protagonist = WORKER) = held(fixtureJob(player)) as FixtureJob?

    fun coins(): Int? = (held(fixtureWallet(WORKER)) as FixtureWallet?)?.coins

    override fun close() = runtime.close()
}

private suspend fun workshop(body: suspend Workshop.() -> Unit) {
    val active = routeFixtureCatalog.activate("deadlines")
    active.owner.use {
        active.lease.use { lease ->
            storedDatabase { store ->
                Workshop(lease as RealmCatalogLease, store).use {
                    it.drain()
                    it.body()
                }
            }
        }
    }
}

val DeadlinesTest by testSuite {
    test("a job ends once its time has passed, and pays once, also when the realm was down at that time") {
        workshop {
            commit(StartJob(FixtureJob(WORKER, pay = 5, at = inside(10.minutes))))
            after(9.minutes)
            earned() shouldBe 0

            time += 1.minutes
            restart()
            drain()
            earned() shouldBe 5
            job() shouldBe null

            restart()
            after(1.minutes)
            earned() shouldBe 5
        }
    }

    test("a realm that stopped between a job's end and its pay still pays it once") {
        workshop {
            commit(StartJob(FixtureJob(WORKER, pay = 5, at = inside(1.minutes))))
            time += 1.minutes
            admitted().size shouldBe 1

            restart()
            drain()
            earned() shouldBe 5
        }
    }

    test("a job started again replaces the first, and a stopped job never ends") {
        workshop {
            commit(StartJob(FixtureJob(WORKER, pay = 5, at = inside(1.minutes))))
            commit(StartJob(FixtureJob(WORKER, pay = 7, at = inside(3.minutes))))
            after(2.minutes)
            earned() shouldBe 0
            after(1.minutes)
            earned() shouldBe 7

            commit(StartJob(FixtureJob(WORKER, pay = 5, at = inside(1.minutes))))
            commit(StopJob(WORKER))
            after(2.minutes)
            earned() shouldBe 7
        }
    }

    test("a job changed without moving its end pays what it says when it ends") {
        workshop {
            val end = inside(1.minutes)
            commit(StartJob(FixtureJob(WORKER, pay = 5, at = end)))
            commit(StartJob(FixtureJob(WORKER, pay = 6, at = end)))
            after(1.minutes)
            earned() shouldBe 6
        }
    }

    test("a job that was replaced or stopped while its end was being handled cannot pay any more") {
        workshop {
            val end = inside(1.minutes)

            suspend fun overtaken(vararg writes: Write) {
                commit(StartJob(FixtureJob(WORKER, pay = 5, at = end)))
                time += 1.minutes
                val work = admitted().single()
                val late = store.view("publication", work.owners)
                late.set(checkNotNull(work.deadline).address, null)
                writes.forEach(::commit)
                store.complete(work, late.result()) shouldBe false
            }
            overtaken(StartJob(FixtureJob(WORKER, pay = 7, at = inside(5.minutes))))
            drain()
            earned() shouldBe 0
            job()?.pay shouldBe 7

            // The same moment again is another job, so it ends as well, and only that one pays.
            overtaken(StopJob(WORKER), StartJob(FixtureJob(WORKER, pay = 9, at = end)))
            after(1.seconds)
            earned() shouldBe 9
        }
    }

    test("a job that ends sooner than the one everything waited for ends at its own time") {
        val other = Protagonist(PrincipalId("minecraft", "apprentice"))
        workshop {
            commit(StartJob(FixtureJob(WORKER, pay = 5, at = inside(10.minutes))))
            drain()
            commit(StartJob(FixtureJob(other, pay = 3, at = inside(1.minutes))))
            after(1.minutes)
            earned(other) shouldBe 3
            earned() shouldBe 0
        }
    }

    test("a player who is reset takes their job with them, before and after it ended") {
        workshop {
            commit(StartJob(FixtureJob(WORKER, pay = 5, at = inside(1.minutes))))
            store.purge(ownerOf(WORKER), forget = false) shouldBe true
            after(1.minutes)
            earned() shouldBe 0

            commit(StartJob(FixtureJob(WORKER, pay = 5, at = inside(1.minutes))))
            time += 1.minutes
            admitted().size shouldBe 1
            store.purge(ownerOf(WORKER), forget = false) shouldBe true
            store.work(10).filter { it.deadline != null }.shouldBeEmpty()
            after(1.minutes)
            earned() shouldBe 0
        }
    }

    test("a value nothing handles the end of is only removed") {
        workshop {
            commit(Glow(WORKER, 1.minutes))
            after(30.seconds)
            (held(fixtureGlow(WORKER)) != null) shouldBe true
            after(30.seconds)
            held(fixtureGlow(WORKER)) shouldBe null
        }
    }

    test("a refused end keeps the job and its reason, is not tried again, and is forgotten once the job starts anew") {
        workshop {
            val refused = FixtureJob(WORKER, pay = -1, at = inside(1.minutes))
            commit(StartJob(refused))
            after(1.minutes)
            job()?.pay shouldBe -1
            store.refusals(10).map { it.reason } shouldBe listOf("Nobody pays to work")

            // A correction that leaves the end alone does not bring back an end that has passed.
            commit(StartJob(refused.copy(pay = 4)))
            restart()
            after(1.minutes)
            earned() shouldBe 0

            commit(StartJob(refused.copy(pay = 4, at = inside(1.minutes))))
            store.refusals(10).shouldBeEmpty()
            after(1.minutes)
            earned() shouldBe 4
        }
    }

    test("an end whose handler misses a required input keeps the value and names the input, and waits for another end") {
        workshop {
            val wage = FixtureWage(WORKER, coins = 5, at = inside(1.minutes))
            commit(PromiseWage(wage))
            drain()
            // The same missing input only skips the handler of an ordinary event.
            store.refusals(10).shouldBeEmpty()

            after(1.minutes)
            held(fixtureWage(WORKER)) shouldBe wage
            coins() shouldBe null
            store.refusals(10).map { it.reason } shouldBe
                listOf("Required input wallet: com.typewritermc.testing.routes.FixtureWallet is missing")

            // The input arriving late does not bring back an end that has passed.
            commit(FillWallet(WORKER, 1))
            restart()
            after(1.minutes)
            held(fixtureWage(WORKER)) shouldBe wage
            coins() shouldBe 1
            store.refusals(10).size shouldBe 1

            commit(PromiseWage(wage.copy(at = inside(1.minutes))))
            store.refusals(10).shouldBeEmpty()
            after(1.minutes)
            held(fixtureWage(WORKER)) shouldBe null
            coins() shouldBe 6
        }
    }

    test("an end whose handler decides to write nothing is over") {
        workshop {
            commit(FillWallet(WORKER, 1))
            commit(PromiseWage(FixtureWage(WORKER, coins = 0, at = inside(1.minutes))))
            after(1.minutes)
            held(fixtureWage(WORKER)) shouldBe null
            coins() shouldBe 2
            store.refusals(10).shouldBeEmpty()
        }
    }

    test("an ending job can start again for later, but not for a time that has passed") {
        workshop {
            commit(StartJob(FixtureJob(WORKER, pay = 5, at = inside(1.minutes), again = inside(3.minutes))))
            after(1.minutes)
            earned() shouldBe 5
            after(2.minutes)
            earned() shouldBe 10
            job() shouldBe null

            commit(StartJob(FixtureJob(WORKER, pay = 5, at = inside(1.minutes), again = inside(1.minutes))))
            after(1.minutes)
            earned() shouldBe 10
            store.refusals(10).map { it.reason } shouldBe
                listOf("A value that ended cannot be stored again for a time that has passed")
        }
    }

    test("two workers that find a long backlog pay every job once") {
        val players = List(300) { Protagonist(PrincipalId("minecraft", "worker$it")) }
        workshop {
            players.forEach { commit(StartJob(FixtureJob(it, pay = 1, at = inside(1.minutes)))) }
            time += 1.minutes
            start().use { second ->
                coroutineScope {
                    launch(Dispatchers.IO) { drain() }
                    launch(Dispatchers.IO) { drain(second) }
                }
            }
            drain()
            players.map { earned(it) }.distinct() shouldBe listOf(1)
        }
    }
}

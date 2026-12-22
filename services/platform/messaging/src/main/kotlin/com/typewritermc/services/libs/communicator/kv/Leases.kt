package com.typewritermc.services.libs.communicator.kv

import io.opentelemetry.api.OpenTelemetry
import io.opentelemetry.api.common.AttributeKey
import io.opentelemetry.api.common.Attributes
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.SendChannel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.time.Clock
import java.time.Instant
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.logging.Logger
import kotlin.coroutines.ContinuationInterceptor
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import kotlin.time.toJavaDuration

/**
 * How long leased keys live. A held key is rewritten every [refresh] with [ttl], so a holder that loses the broker for
 * less than [ttl] loses nothing; a released key stays vacant for [vacancy], its holder kind's time for a takeover. A
 * failed request waits [retry] before it tries again. A claim read more than [skew] ahead of the reader's clock is
 * reported.
 */
data class LeaseTimings(
    val refresh: Duration,
    val ttl: Duration,
    val vacancy: Duration,
    val retry: Duration = 1.seconds,
    val skew: Duration = 1.seconds,
) {
    init {
        require(refresh < ttl) { "A held key is refreshed before it expires." }
    }
}

/** One leased key's entry: who holds it, if anyone, and the [value] it keeps; [H] identifies holders. */
data class LeaseEntry<H : Comparable<H>, V>(
    val state: LeaseState<H>,
    val value: V,
) {
    /** The holder keeping the key alive, or null while the key is vacant. */
    val holder: H?
        get() =
            when (val state = state) {
                is LeaseState.Held -> state.holder
                is LeaseState.Vacant -> null
            }
}

/**
 * Who holds a leased key. A held key names its holder and when its claim began; a vacant key is alive but held by
 * nobody: its [last][Vacant.last] holder released it, and it waits for a takeover until its vacancy ends.
 *
 * A holder keeps its name when it restarts and may claim a key again, so a held key also names the holder's run
 * ([activation][Held.activation]) and this one hold of the key ([claim][Held.claim]). Neither orders claims.
 */
sealed interface LeaseState<out H : Comparable<@UnsafeVariance H>> {
    data class Held<H : Comparable<H>>(
        val holder: H,
        val claimed: Instant,
        val activation: String,
        val claim: String,
    ) : LeaseState<H> {
        /** Whether this claim is newer than [other]: claimed later, or at the same instant by a greater holder. */
        fun newerThan(other: Held<H>): Boolean = claimed > other.claimed || (claimed == other.claimed && holder > other.holder)
    }

    data class Vacant<H : Comparable<H>>(
        val last: H,
    ) : LeaseState<H>
}

/**
 * What a claim's write finds under its key, from which it derives the value it writes: an entry it can read is [Kept],
 * a key this claim wrote before that no longer holds a readable entry [Expired], and a first write that finds none
 * [None]. A value no holder can read counts as no entry, as absent does.
 */
sealed interface LeasePrevious<out V> {
    /** The key keeps an entry with [value]. */
    data class Kept<V>(
        val value: V,
    ) : LeasePrevious<V>

    /** This claim wrote the key before, and its entry is gone, so the key expired under the claim. */
    data object Expired : LeasePrevious<Nothing>

    /** This claim never wrote the key, and the key keeps no entry. */
    data object None : LeasePrevious<Nothing>
}

/**
 * A key this holder claims, from the moment of the claim until its release or its loss to a newer claim: the instant
 * it was [claimed] at, what the write that began the key's current life found under it ([landed]), and how many
 * [lives] the key began under the claim. A life begins with the claim's first landed write and again with each write
 * after the key expired under the claim, which finds [LeasePrevious.Expired], so a key that expires twice tells two new
 * lives. [landed] is null and [lives] zero until the claim's first write landed. [id] names this hold of the key: each
 * claim has its own, and a claim whose key expired gets a new one before it writes the key back.
 */
data class LeaseClaim<out V>(
    val id: String,
    val claimed: Instant,
    val landed: LeasePrevious<V>?,
    val lives: Int,
)

/** One change a follow of a lease bucket reports. */
sealed interface LeaseChange<out H : Comparable<@UnsafeVariance H>, out V> {
    /** [key] holds [entry] as of [revision]. */
    data class Put<H : Comparable<H>, V>(
        val key: String,
        val entry: LeaseEntry<H, V>,
        val revision: Long,
    ) : LeaseChange<H, V>

    /** [key]'s entry is gone; [last] is the last entry the follow saw under it. */
    data class Expired<H : Comparable<H>, V>(
        val key: String,
        val last: LeaseEntry<H, V>,
    ) : LeaseChange<H, V>

    /**
     * The follow of [filter] began: what it reports under [filter] from now on belongs to this follow, never to an
     * earlier one of the same filter, and its keys arrive until [Caught].
     */
    data class Opened(
        val filter: String,
    ) : LeaseChange<Nothing, Nothing>

    /** The follow of [filter] ended: nothing more is reported under it until it opens again. */
    data class Closed(
        val filter: String,
    ) : LeaseChange<Nothing, Nothing>

    /** Every key under [filter] was reported as it stood when its watch began; what follows happened later. */
    data class Caught(
        val filter: String,
    ) : LeaseChange<Nothing, Nothing>
}

/**
 * Follows this store's keys under the key filters [filters] names at each moment, such as a protagonist's sessions
 * `minecraft.<uuid>.*`: a filter added reports [LeaseChange.Opened] and opens a watch, which reports each live entry
 * under it and then [LeaseChange.Caught]; a filter removed closes its watch and reports [LeaseChange.Closed], after
 * everything its watch reported and before anything a later follow of it does. A filter removed and added again before
 * the follow saw the removal stays followed, with no close or open. Each entry is reported once per
 * revision, also where filters overlap or a watch replays it, and a value no holder can read changes nothing. A key that
 * ends is reported with the last entry the follow saw under it, so a vacant entry tells who left it. A watch ends when
 * its connection breaks or the bucket is gone; the follow watches again after [retry], and a key the new watch does not
 * replay ended meanwhile, whether or not the bucket still kept its marker.
 */
fun <H : Comparable<H>, V> LeaseStore<H, V>.follow(
    filters: Flow<Set<String>>,
    retry: Duration = 1.seconds,
): Flow<LeaseChange<H, V>> =
    channelFlow {
        val events = Channel<Followed>(Channel.UNLIMITED)
        launch {
            val watchers = HashMap<String, Job>()
            filters.collect { wanted ->
                (watchers.keys - wanted).forEach { filter ->
                    watchers.remove(filter)?.cancelAndJoin()
                    events.send(Followed.Closed(filter))
                }
                (wanted - watchers.keys).forEach { filter ->
                    events.send(Followed.Opened(filter))
                    watchers[filter] = launch { watch(filter, retry, events) }
                }
            }
        }
        val follower = Follower(codec)
        for (event in events) follower.apply(event).forEach { send(it) }
    }

/** Watches [filter] while a connection is there, again after each break and after [retry] once a watch failed. */
private suspend fun LeaseStore<*, *>.watch(
    filter: String,
    retry: Duration,
    events: SendChannel<Followed>,
) {
    buckets.collectLatest { buckets ->
        if (buckets == null) return@collectLatest
        while (true) {
            val opened = buckets.open(name) as? KeyValueOpen.Opened
            val watching = opened?.bucket?.watch(filter) as? KeyValueWatch.Watching
            if (watching != null) {
                events.send(Followed.Started(filter))
                watching.changes.collect { events.send(Followed.Change(filter, it)) }
            }
            delay(retry)
        }
    }
}

/** What a follow's watches report to the one loop that keeps its state. */
private sealed interface Followed {
    data class Opened(
        val filter: String,
    ) : Followed

    data class Closed(
        val filter: String,
    ) : Followed

    /** A watch of [filter] began, so the keys it replays until it caught up are all the keys under it. */
    data class Started(
        val filter: String,
    ) : Followed

    data class Change(
        val filter: String,
        val change: KeyValueChange,
    ) : Followed
}

/**
 * The state of one follow: the last entry and revision of every key under an open filter, and the keys each watch
 * replayed since it began, until it caught up. A key a replay leaves out ended while no watch ran, marker kept or not.
 */
private class Follower<H : Comparable<H>, V>(
    private val codec: LeaseCodec<H, V>,
) {
    private val known = HashMap<String, Known<H, V>>()
    private val open = HashSet<String>()
    private val replayed = HashMap<String, MutableSet<String>>()

    fun apply(event: Followed): List<LeaseChange<H, V>> =
        when (event) {
            is Followed.Opened -> {
                open += event.filter
                listOf(LeaseChange.Opened(event.filter))
            }

            is Followed.Closed -> {
                open -= event.filter
                replayed -= event.filter
                known.keys.removeAll { key -> open.none { keyMatches(it, key) } }
                listOf(LeaseChange.Closed(event.filter))
            }

            is Followed.Started -> {
                replayed[event.filter] = HashSet()
                emptyList()
            }

            is Followed.Change -> {
                change(event.filter, event.change)
            }
        }

    private fun change(
        filter: String,
        change: KeyValueChange,
    ): List<LeaseChange<H, V>> =
        when (change) {
            is KeyValueChange.Put -> {
                replayed[filter]?.add(change.entry.key)
                put(change.entry)
            }

            is KeyValueChange.Expired -> {
                replayed[filter]?.add(change.key)
                listOfNotNull(expire(change.key))
            }

            KeyValueChange.Caught -> {
                val seen = replayed.remove(filter).orEmpty()
                val ended = known.keys.filter { keyMatches(filter, it) && it !in seen }
                ended.mapNotNull(::expire) + LeaseChange.Caught(filter)
            }
        }

    /** A value no holder can read counts as no entry: it changes nothing a follower knows. */
    private fun put(entry: KeyValueEntry): List<LeaseChange<H, V>> {
        val decoded = codec.decode(entry.value) ?: return emptyList()
        val last = known[entry.key]
        if (last != null && last.revision >= entry.revision) return emptyList()
        known[entry.key] = Known(decoded, entry.revision)
        return listOf(LeaseChange.Put(entry.key, decoded, entry.revision))
    }

    private fun expire(key: String): LeaseChange<H, V>? = known.remove(key)?.let { LeaseChange.Expired(key, it.entry) }

    private class Known<H : Comparable<H>, V>(
        val entry: LeaseEntry<H, V>,
        val revision: Long,
    )
}

/** Writes a lease's entry and reads it back; [decode] returns null for a value it cannot read, which counts as no entry. */
interface LeaseCodec<H : Comparable<H>, V> {
    fun encode(entry: LeaseEntry<H, V>): ByteArray

    fun decode(bytes: ByteArray): LeaseEntry<H, V>?
}

/**
 * Where one kind of lease lives: the bucket [name], reached through [buckets] while a connection is there, whose entries
 * [codec] writes and reads back.
 */
data class LeaseStore<H : Comparable<H>, V>(
    val buckets: StateFlow<KeyValueBuckets?>,
    val name: String,
    val codec: LeaseCodec<H, V>,
)

/**
 * The keys one holder leases in one [store]: a session, a mirror, a demand entry. Each key names one holder at a time,
 * and of two holders claiming a key the newer claim holds it, whatever order the broker sees their writes in.
 *
 * A [claim] writes the key naming this holder, the instant its caller claimed it at, and its value; the caller stamps
 * where the claim happens (a session's connection), so a holder that sees it late still claims at that instant. Whenever a claim reads the key, also after a conflict, it writes over an absent,
 * unreadable or vacant entry, its own, or an older claim; a newer claim of another holder means the key is lost for
 * good. A held key is rewritten every refresh with the time to live and follows the same rule on a conflict, except
 * that a vacant entry means another holder took the key and let it go, so the key is lost for good: once a newer
 * claim took a key, the holder it took the key from never writes it again, even after that claim was released. A held
 * key that expired during an outage is written again. A [release] writes the key vacant at its own revision, with the vacancy as its time to live:
 * the key stays alive for a takeover, but nobody holds it, and it names this holder as the one that left it. A conflict on a key this holder still holds came from its own
 * write whose answer was lost, so the release goes on at the key's current revision; a release never writes over
 * another holder's claim. A conflict costs one read and one write; only a failed request waits before it tries again.
 * [close] stops every write and leaves the keys, so a reloaded holder takes them over and a crashed one lets them
 * expire.
 *
 * Calls return at once; their writes run on [parent]'s dispatcher, per key in the order of the calls, and a newer call
 * stops an older claim before its next write.
 *
 * A lease has two halves. The holder half, [claims], is what this holder claims, known without the broker from the
 * claim on. The reader half, [follow], watches the keys under the filters its caller needs, whoever holds them; a
 * followed entry the claim rule forbids writing over makes this holder's claim lose at once.
 *
 * Every held entry names [activation], the holder's current run, and the id [ids] gave the claim.
 *
 * Each parameter is something its holder decides once: who it is, where it keeps its leases and how it tells time.
 */
@Suppress("LongParameterList")
class Leases<H : Comparable<H>, V>(
    private val holder: H,
    private val store: LeaseStore<H, V>,
    private val timings: LeaseTimings,
    private val activation: String,
    parent: CoroutineScope,
    private val clock: Clock = Clock.systemUTC(),
    openTelemetry: OpenTelemetry = OpenTelemetry.noop(),
    private val ids: () -> String = { UUID.randomUUID().toString() },
) : AutoCloseable {
    private val codec = store.codec
    private val scope = CoroutineScope(parent.coroutineContext + SupervisorJob(parent.coroutineContext[Job]))
    private val slots = ConcurrentHashMap<String, Slot<H, V>>()
    private val ahead =
        openTelemetry
            .meterBuilder(Leases::class.java.name)
            .build()
            .counterBuilder("typewriter.lease.claim.ahead")
            .setDescription("Claims read further ahead of this holder's clock than the skew bound, so their order may be wrong")
            .setUnit("{claim}")
            .build()
    private val bucketAttributes = Attributes.of(AttributeKey.stringKey("lease.bucket"), store.name)

    private val claimsNow = MutableStateFlow<Map<String, LeaseClaim<V>>>(emptyMap())

    /**
     * The keys this holder claims now, known without the broker: a key is here from its [claim] until its [release] or
     * its loss to a newer claim, with what the write that began the key's current life found under it once that write
     * landed: the claim's first write, or a write after the key expired under the claim.
     */
    val claims: StateFlow<Map<String, LeaseClaim<V>>> = claimsNow.asStateFlow()

    private val claimObservers = CopyOnWriteArrayList<() -> Unit>()

    /**
     * Calls [changed] after each change of [claims], on the thread that made it and before that thread goes on: a
     * [claim] or [release] on the caller's, a landed write or a loss on the write's. [changed] reads [claims] itself;
     * it runs outside this holder's maps, so it may call back in. Until the returned handle closes.
     */
    fun observeClaims(changed: () -> Unit): AutoCloseable {
        claimObservers += changed
        return AutoCloseable { claimObservers -= changed }
    }

    private fun claimsChanged() = claimObservers.forEach { it() }

    /**
     * Follows the keys under [filters], as [LeaseStore.follow] does, and applies what it sees to this holder's claims:
     * an entry a claimed key could not be written over by the claim rule, because a newer claim of another holder took
     * it, or a vacancy came after this holder's own write, makes the claim lose at once, before its next write.
     */
    fun follow(filters: Flow<Set<String>>): Flow<LeaseChange<H, V>> =
        store.follow(filters, timings.retry).onEach { if (it is LeaseChange.Put) observed(it) }

    /**
     * Claims [key] for this holder as of [claimed], the instant the claim happened on this holder's clock. [value]
     * derives each write's value from what the write finds under the key. Every write of the claim, its refreshes
     * included, runs in [context], which only describes the work, such as whom it is for: a Job in it would outlive
     * [close] and a dispatcher would move the writes off [parent]'s, so either is refused.
     */
    fun claim(
        key: String,
        claimed: Instant,
        context: CoroutineContext = EmptyCoroutineContext,
        value: (previous: LeasePrevious<V>) -> V,
    ) {
        requireDescribing(context)
        val claim = Claim(LeaseState.Held(holder, claimed, activation, ids()), value)
        val (slot, call) =
            call(key) { slot ->
                slot.claim = claim
                claimsNow.update { it + (key to LeaseClaim(claim.state.claim, claimed, landed = null, lives = 0)) }
            }
        claimsChanged()
        scope.launch(context, start = CoroutineStart.UNDISPATCHED) {
            slot.lock.withLock {
                slot.refresher?.cancelAndJoin()
                slot.refresher = null
                when (val taken = take(key, claim, slot, call)) {
                    is Taken.Held -> {
                        slot.held = taken.held
                        landed(key, slot, claim, taken.found)
                        if (slot.calls == call && slot.lost !== claim) {
                            slot.refresher = scope.launch(context) { refresh(key, slot, taken.held) }
                        }
                    }

                    // A newer call came: it leaves the key the way it finds it, so a release still vacates the last held key.
                    Taken.Superseded -> {
                        Unit
                    }

                    Taken.Lost -> {
                        lose(key, slot, claim)
                    }
                }
            }
        }
    }

    /**
     * Lets [key] go: it stays vacant for the vacancy, held by nobody, so this holder or another can take it over. Its
     * writes run in [context], which only describes the work, as a [claim]'s does; a Job or a dispatcher is refused.
     */
    fun release(
        key: String,
        context: CoroutineContext = EmptyCoroutineContext,
    ) {
        requireDescribing(context)
        val (slot, call) =
            call(key) { slot ->
                slot.claim = null
                claimsNow.update { it - key }
            }
        claimsChanged()
        scope.launch(context, start = CoroutineStart.UNDISPATCHED) {
            slot.lock.withLock {
                slot.refresher?.cancelAndJoin()
                slot.refresher = null
                slot.held?.let { vacate(key, it) }
                slot.held = null
                // Forget the key unless a call came since, so a holder keeps no state for keys it let go.
                slots.computeIfPresent(key) { _, current -> current.takeUnless { it === slot && it.calls == call } }
            }
        }
    }

    /** Stops every write and leaves the keys as they are. */
    override fun close() {
        scope.cancel()
    }

    /** Counts a call on [key]'s slot and [records] it, atomically with the slot's creation and removal. */
    private fun call(
        key: String,
        records: (Slot<H, V>) -> Unit,
    ): Pair<Slot<H, V>, Long> {
        var call = 0L
        val slot =
            slots.compute(key) { _, current ->
                (current ?: Slot()).also {
                    call = ++it.calls
                    records(it)
                }
            }!!
        return slot to call
    }

    /** Applies a followed entry of a key this holder claims: the claim loses when the claim rule forbids writing over it. */
    private fun observed(change: LeaseChange.Put<H, V>) {
        val slot = slots[change.key] ?: return
        val claim = slot.claim ?: return
        if (slot.lost === claim) return
        val held = slot.held?.takeIf { it.claim === claim }
        val forbids =
            when {
                // Not landed yet: the claim's own write would read this entry and follow the claim rule.
                held == null -> loses(change.entry, claim, takesVacant = true)

                // Written after this holder's write, so this holder's next refresh would conflict and read it.
                change.revision > held.revision -> loses(change.entry, claim, takesVacant = false)

                else -> false
            }
        if (forbids) lose(change.key, slot, claim)
    }

    /**
     * The claim rule: a claim never writes over a newer claim of another holder, and a write that is no first write
     * ([takesVacant] false) never writes over a vacancy, which a newer claim left after taking the key.
     */
    private fun loses(
        found: LeaseEntry<H, V>?,
        claim: Claim<H, V>,
        takesVacant: Boolean,
    ): Boolean {
        val other =
            when (val state = found?.state) {
                is LeaseState.Held -> state.takeIf { it.holder != holder }
                is LeaseState.Vacant, null -> null
            }
        return (other != null && other.newerThan(claim.state)) || (found?.state is LeaseState.Vacant && !takesVacant)
    }

    /**
     * Notes in [claims] what [claim]'s write found and that a life began, when it is the claim's first landed write or
     * the key had expired.
     */
    private fun landed(
        key: String,
        slot: Slot<H, V>,
        claim: Claim<H, V>,
        found: LeasePrevious<V>,
    ) {
        claimsNow.update { claims ->
            val current = claims[key]
            if (current == null || slot.claim !== claim || (current.landed != null && found != LeasePrevious.Expired)) {
                claims
            } else {
                claims + (key to current.copy(landed = found, lives = current.lives + 1))
            }
        }
        claimsChanged()
    }

    /** Writes [claim] under [key] until it holds the key, a newer claim holds it, or a newer call on the key came. */
    private suspend fun take(
        key: String,
        claim: Claim<H, V>,
        slot: Slot<H, V>,
        call: Long,
    ): Taken<H, V> {
        while (slot.calls == call) {
            if (slot.lost === claim) return Taken.Lost
            val bucket = bucket()
            val outcome =
                bucket?.let { write(it, key, claim, takesVacant = true) { slot.calls == call && slot.lost !== claim } } ?: Write.Failed
            when (outcome) {
                is Write.Held -> return Taken.Held(outcome.held, outcome.found)
                Write.Lost -> return Taken.Lost
                Write.Conflict -> continue
                Write.Failed -> delay(timings.retry)
            }
        }
        return Taken.Superseded
    }

    /**
     * Reads [key] and writes [claim] over it when the rule lets it: over an absent or unreadable entry, its own, an older
     * claim, or a vacant entry when [takesVacant]. [wrote] says whether the claim wrote the key before. [current] says whether the call is still the slot's latest, checked right before the write.
     */
    private suspend fun write(
        bucket: KeyValueBucket,
        key: String,
        claim: Claim<H, V>,
        takesVacant: Boolean,
        wrote: Boolean = false,
        current: () -> Boolean = { true },
    ): Write<H, V> =
        when (val read = bucket.get(key)) {
            is KeyValueRead.Failed -> {
                Write.Failed
            }

            KeyValueRead.Absent -> {
                if (!current()) return Write.Conflict
                val previous = previous(null, wrote)
                if (previous == LeasePrevious.Expired) renew(key, claim)
                val entry = LeaseEntry(claim.state, claim.value(previous))
                bucket.create(key, codec.encode(entry), timings.ttl).outcome(entry, claim, previous)
            }

            is KeyValueRead.Found -> {
                val found = codec.decode(read.entry.value)
                (found?.state as? LeaseState.Held)?.takeIf { it.holder != holder }?.let(::report)
                if (loses(found, claim, takesVacant)) return Write.Lost
                if (!current()) return Write.Conflict
                val previous = previous(found?.value, wrote)
                if (previous == LeasePrevious.Expired) renew(key, claim)
                val entry = LeaseEntry(claim.state, claim.value(previous))
                bucket.update(key, codec.encode(entry), timings.ttl, read.entry.revision).outcome(entry, claim, previous)
            }
        }

    /**
     * Gives [claim] a new id before it writes back [key], which expired: while the key was gone nobody could tell who
     * held it. [claims] tells the new id before any reader can see it.
     */
    private fun renew(
        key: String,
        claim: Claim<H, V>,
    ) {
        claim.state = claim.state.copy(claim = ids())
        slots.computeIfPresent(key) { _, current ->
            if (current.claim === claim) {
                claimsNow.update { claims -> claims[key]?.let { claims + (key to it.copy(id = claim.state.claim)) } ?: claims }
            }
            current
        }
        claimsChanged()
    }

    /**
     * Rewrites the held key every refresh. A conflict means another write came after this holder's: it reads the key
     * again and writes it by the claim rule, but a vacant key was taken and let go by a newer claim, so it is lost.
     */
    private suspend fun refresh(
        key: String,
        slot: Slot<H, V>,
        initial: Held<H, V>,
    ) {
        var held = initial
        while (slot.lost !== held.claim) {
            delay(timings.refresh)
            val bucket = bucket() ?: continue
            when (val written = bucket.update(key, codec.encode(held.entry), timings.ttl, held.revision)) {
                is KeyValueWrite.Written -> {
                    held = held.copy(revision = written.revision)
                }

                KeyValueWrite.Conflict -> {
                    when (val again = write(bucket, key, held.claim, takesVacant = false, wrote = true)) {
                        is Write.Held -> {
                            held = again.held
                            landed(key, slot, held.claim, again.found)
                        }

                        Write.Lost -> {
                            return lose(key, slot, held.claim)
                        }

                        // Tried again at the next refresh.
                        Write.Conflict, Write.Failed -> {
                            Unit
                        }
                    }
                }

                is KeyValueWrite.Failed -> {
                    Unit
                }
            }
            if (slot.lost !== held.claim) slot.held = held
        }
    }

    /**
     * Writes [held] vacant with the vacancy as its time to live, until it is written, the key is no longer this holder's,
     * or the key is gone. A conflict on a key this holder still holds came from its own write whose answer was lost.
     */
    private suspend fun vacate(
        key: String,
        held: Held<H, V>,
    ) {
        var revision = held.revision
        while (true) {
            when (val step = bucket()?.let { vacateAt(it, key, held, revision) } ?: Vacate.Retry) {
                Vacate.Done -> return
                is Vacate.Again -> revision = step.revision
                Vacate.Retry -> delay(timings.retry)
            }
        }
    }

    /** One try of [vacate] at [revision]: done, again at the key's current revision, or again after the retry wait. */
    private suspend fun vacateAt(
        bucket: KeyValueBucket,
        key: String,
        held: Held<H, V>,
        revision: Long,
    ): Vacate =
        when (bucket.update(key, codec.encode(held.entry.copy(state = LeaseState.Vacant(holder))), timings.vacancy, revision)) {
            is KeyValueWrite.Written -> {
                Vacate.Done
            }

            KeyValueWrite.Conflict -> {
                when (val read = bucket.get(key)) {
                    is KeyValueRead.Found -> {
                        if (codec.decode(read.entry.value)?.holder == holder) Vacate.Again(read.entry.revision) else Vacate.Done
                    }

                    KeyValueRead.Absent -> {
                        Vacate.Done
                    }

                    is KeyValueRead.Failed -> {
                        Vacate.Retry
                    }
                }
            }

            is KeyValueWrite.Failed -> {
                Vacate.Retry
            }
        }

    /** Logs and counts [found] when its claim is further ahead of this holder's clock than the skew bound. */
    private fun report(found: LeaseState.Held<H>) {
        val bound = clock.instant().plus(timings.skew.toJavaDuration())
        if (found.claimed <= bound) return
        ahead.add(1, bucketAttributes)
        log.warning(
            "A claim of ${found.holder} in ${store.name} is stamped ${found.claimed}, " +
                "beyond the skew bound of this holder's clock ($bound); " +
                "leases order claims by these stamps, so the holders' clocks disagree",
        )
    }

    /** Refuses a call's [context] unless it only describes the work: no Job and no dispatcher. */
    private fun requireDescribing(context: CoroutineContext) {
        require(context[Job] == null) { "A lease call's context must not hold a Job, which would outlive close: $context" }
        require(context[ContinuationInterceptor] == null) {
            "A lease call's context must not hold a dispatcher, which would move the writes off the holder's: $context"
        }
    }

    private suspend fun bucket(): KeyValueBucket? =
        when (
            val opened =
                store.buckets
                    .filterNotNull()
                    .first()
                    .open(store.name)
        ) {
            is KeyValueOpen.Opened -> opened.bucket
            KeyValueOpen.Missing, is KeyValueOpen.Failed -> null
        }

    private fun KeyValueWrite.outcome(
        entry: LeaseEntry<H, V>,
        claim: Claim<H, V>,
        found: LeasePrevious<V>,
    ): Write<H, V> =
        when (this) {
            is KeyValueWrite.Written -> Write.Held(Held(entry, revision, claim), found)
            KeyValueWrite.Conflict -> Write.Conflict
            is KeyValueWrite.Failed -> Write.Failed
        }

    /**
     * Lets [key] go after a newer claim took it from [claim]: the claim stops before its next write, wherever it is, and
     * leaves [claims] unless a newer call on the key came since.
     */
    private fun lose(
        key: String,
        slot: Slot<H, V>,
        claim: Claim<H, V>,
    ) {
        slot.lost = claim
        slot.held = null
        slot.refresher?.cancel()
        slot.refresher = null
        slots.computeIfPresent(key) { _, current ->
            if (current.claim === claim) claimsNow.update { it - key }
            current
        }
        claimsChanged()
    }

    private class Slot<H : Comparable<H>, V> {
        val lock = Mutex()

        /** Counts the calls on the key, so an older claim stops before its next write once a newer call came. */
        @Volatile
        var calls = 0L

        /** The claim the latest call made, or null after a release. */
        @Volatile
        var claim: Claim<H, V>? = null

        /** The claim a newer claim of another holder took the key from; it writes the key never again. */
        @Volatile
        var lost: Claim<H, V>? = null

        @Volatile
        var held: Held<H, V>? = null

        @Volatile
        var refresher: Job? = null
    }

    /** A claim as it was made: its instant, and how it derives its value from the value the key kept. */
    private class Claim<H : Comparable<H>, V>(
        @Volatile
        var state: LeaseState.Held<H>,
        val value: (previous: LeasePrevious<V>) -> V,
    )

    /** A key this holder wrote: the entry, the revision it is at, and the claim that keeps it. */
    private data class Held<H : Comparable<H>, V>(
        val entry: LeaseEntry<H, V>,
        val revision: Long,
        val claim: Claim<H, V>,
    )

    private sealed interface Write<out H : Comparable<@UnsafeVariance H>, out V> {
        /** The write landed; [found] is what it found under the key. */
        data class Held<H : Comparable<H>, V>(
            val held: Leases.Held<H, V>,
            val found: LeasePrevious<V>,
        ) : Write<H, V>

        data object Conflict : Write<Nothing, Nothing>

        data object Lost : Write<Nothing, Nothing>

        data object Failed : Write<Nothing, Nothing>
    }

    private sealed interface Vacate {
        data object Done : Vacate

        data class Again(
            val revision: Long,
        ) : Vacate

        data object Retry : Vacate
    }

    private sealed interface Taken<out H : Comparable<@UnsafeVariance H>, out V> {
        data class Held<H : Comparable<H>, V>(
            val held: Leases.Held<H, V>,
            val found: LeasePrevious<V>,
        ) : Taken<H, V>

        data object Superseded : Taken<Nothing, Nothing>

        data object Lost : Taken<Nothing, Nothing>
    }

    private companion object {
        val log: Logger = Logger.getLogger(Leases::class.java.name)
    }
}

/** What a write finds: the entry's [kept] value, or no readable entry under a key the claim [wrote] before or never wrote. */
private fun <V> previous(
    kept: V?,
    wrote: Boolean,
): LeasePrevious<V> =
    when {
        kept != null -> LeasePrevious.Kept(kept)
        wrote -> LeasePrevious.Expired
        else -> LeasePrevious.None
    }

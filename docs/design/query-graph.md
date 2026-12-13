# Query graph

`TrackedGraph` (`services/runtime/formula`, package `formula.graph`) is the incremental core the realm runs checks,
names and `dynamic()` on, and each engine deployment will run its value reads and the demand of its sources on
([live-data.md](live-data.md)). Its contract:
whatever the graph reused, it answers what a graph that has seen nothing else would answer. This record describes the
graph as built; [formula-language.md](formula-language.md#query-graph) describes what the realm computes on it.

## Keys

- **Input key.** A fact of the environment `E`. The graph keeps no copy, only the revision at which it last read
  differently.
- **Query.** A pure computation over what it reads through `QueryReads`. A read that skips the graph goes stale with
  no error.
- **Derived part.** A part of a table the graph derives (see Tables).
- A key is the whole definition of what it answers, so a key holds nothing with a lifetime: no connection, realm or
  session.
- **Variance.** A key declares `in E` and `out T`, and reads declare `out E`, so a key over any source of records (the
  value queries over `ValueSource`) serves a graph over a narrower environment, the realm's or an engine's.

## Edges

- Every read inside a query is an edge `reader -> dependency` that remembers **the revision at which the dependency
  last changed** when the reader read it. A change revision is exact (a value hash can collide and keep a stale reader)
  and lets a table answer what changed since a revision.
- A memo keeps its value, its edges in read order and the revision its value last changed at.
- **Reverse index.** Each key keeps the edges that read it, so an advance finds what a change reaches without looking
  at anything else.

## Advance and clean

- **Advance** starts a revision at a new environment. Of the candidate keys, only those that read differently count as
  changed. Every edge that reads a changed key is marked dirty, and through each reader that had no dirty edge yet, the
  edges that read that reader. Marking stops at a reader already dirty, so it costs the edges it marks.
- **Invariant:** when an edge is dirty, every edge above it is dirty.
- **Clean on read.** A read of a memo without dirty edges returns it. Otherwise the read cleans its dirty edges **in
  read order**: it brings each dependency up to date and compares its change revision with what the edge saw, and
  reruns the query at the first difference. A branch the query no longer takes is never cleaned for nothing.
- **Early cutoff.** A rerun with an equal value keeps its old change revision, so propagation stops there.
- **Incremental queries.** An `IncrementalQuery` with a prior value updates it from the rows that changed since
  (`reads.changes`) instead of computing in full; `Fold` is one. When the change log no longer reaches that far back, it
  computes in full.
- **Reset** forgets every memo, for a change that makes all of them meaningless, such as a new catalog.
- **Pinned and inline reads.** A pinned read answers at one revision. An inline read (`inline(work)`) is pinned too and
  stores nothing: a current result is read as it is, anything else is computed for that read alone, a table part is
  answered from its definition, and the graph's state never changes. An engine handler's read is inline; one that a
  newer revision overtakes throws `StaleRevision` and runs again at the newest.

## Demand

- **Observe.** `observe(key)` makes a key a root of demand until its handle closes. A key is demanded while a path of
  recorded reads leads to it from an observed root: the root, what its result read, and through a derived table or an
  index the source parts and row results it is answered from, also rows that appear later. Demand is necessity in the
  graph, not a registry ([live-data.md](live-data.md#demand)).
- **Counted, with groups as one.** Each demanded key counts the observers and demanded readers that reach it. The
  members of a cycle group count each other, so a group that only its own members still demand ends as one; a loop
  never keeps itself demanded.
- **Grace.** A key that stops being demanded waits out the graph's grace (`GraphDemand.grace`; engines use 10 s); a key
  demanded again within it never closes. A grace ends as a revision starts, or on `expire()`, a revision at the same
  environment.
- **Listener.** The graph tells its `DemandListener` which inputs opened and which closed, as one net change per call,
  one call at a time, in the order it decided them and never under its lock, so a source or a key value follow opens
  and closes what feeds them; a change the listener itself causes reaches it in a next call. Only inputs are reported.
- **Forgetting** is opt in (`GraphDemand.forgets`). A graph built to forget drops a result once its demand ended and its
  grace passed, and one nothing demanded once its grace after it was stored passed, so its results stay as many as its
  demand; its readers are marked as if it changed, and a read computes it again. Engines forget (decided 2026-12-04);
  the realm's graph is built without demand and keeps every result (No eviction).
- A fork carries no demand. A merge or a reset counts the demand again from the observers over the results the graph
  holds then, and a graph that forgets starts the grace of every merged result nothing demands.
- An inline read trusts a stored result over an index only once the graph resolved its indexes at that revision.

## Cycle groups

- A **group** is every query that reads another member, through one loop or several, found after Tarjan: every member
  computes in full and reads everything it would read alone, so the graph finds the whole group, not only the first loop
  met.
- When the group's first member finishes, **every member takes its own recovery value** (`Query.onCycle`), whichever
  member a read met first. A group whose members give no recovery value throws `QueryCycle`.
- A group is **cleaned as a unit**: when no member read anything outside the group that changed, the group stays as it
  is, so an edit that never reaches a cycle reruns none of it.
- **A clean that meets a loop** runs the query, and keeps what the clean found when the run reads every dependency the
  clean looked at. So a loop deep down a long chain is found once, not again at every level the clean went through.

## Tables

- **One table interface.** `Table<E, K, V>` names a key's path and gives three parts: `row(k)`, `rows(prefix)` (every
  row value under a prefix) and `keys(prefix)` (which rows exist under it, values ignored). A reader of `keys` does not
  rerun when a value under the prefix changes.
- **Input table.** Rows come from the environment by key; an advance names the changed keys. Authored values are one
  input table keyed by `ValueLocation` (`RecordValues`, over any `ValueSource`), so an element added to a shared page
  is one new row.
- **Each table.** `EachTable(source)` derives row `k` from the source's row `k` through `RowOf(table, k)`, a plain query
  with its own edges. `covers` decides from a source row alone whether a derived row can exist, so an uncovered row
  costs no result. A table settles on the first read of one of its parts at a revision: it derives only the pending
  keys and commits the rows that changed.
- **Index table.** A source row files under keys of its own choosing (`entries`); the index row under a key holds every
  source row filed there. Every index with pending rows resolves at the first read of a revision, sources first, and
  marks the readers of the rows that changed before anything else reads. Filing reads no index but its source. A source
  row whose entries fail keeps what it filed, and every read of the index fails until it files again.
- **Settled rows** sit in a persistent map grouped by first path element, so a prefix read walks its group, not the
  table.
- **Change log.** Each table logs which rows changed when, so `changes` and `mayHaveChanged` answer what changed since a
  revision. `GraphLimits.maxChanges` bounds a table's log; a question past what it keeps answers null and the asker
  reads in full.
- **Watch.** `Watch(table, prefix)` follows a table from outside the graph: each poll reports the rows that changed
  since the last poll it took, or every row on the first poll and when the log no longer reaches back. A poll costs the
  rows that changed. The check pass is `Watch(CheckFindings)`.

## Forks

- **Persistent bookkeeping.** Memos, the reverse index, the dirty marks, change revisions, settled and resolved table
  rows and which tables derive from which are persistent values the graph swaps under its lock. An edge is immutable;
  a mark is the edge's membership in the graph's set of marked edges.
- A fork is a separate graph at an environment one revision past its base. Making it takes the base's bookkeeping as it
  stands, in constant time, and marks what the changed inputs reach, as an advance does. From then on each goes its own
  way: the base advancing never touches the fork, the fork advances on its own (one staging fork per operation advances
  per staged write) and can be forked again, and the base keeps no record of its forks.
- A fork recomputes what it reads that its base computed only after the fork was made.
- Only a reset of the base, or of a graph it was forked from, makes the fork's reads throw `StaleRevision`.
- A fork's change log holds its own changes; `changes` adds the base's log up to the revision the fork was made at.
- A fork keeps a **journal** of what it wrote: the derived rows and index filings it committed, the tables and indexes
  it settled in full, the results it stored or found unchanged, and the rows and source rows its own changes reached.
- Every graph keeps a **write log** of what it wrote at its current revision once a fork was made at it: results stored
  or found unchanged, derived rows and index filings committed with the parts they changed, and tables found over a
  source. A fork remembers where the log stood when it was made. The log ends at the next advance, merge or reset, and
  the graph keeps no record of its forks.
- `merge(fork)`, when the base is still at the revision `r` the fork was made at and was not reset, takes the fork's
  bookkeeping as it stands, which already marks what the fork changed, and replays onto it what the base wrote after
  the fork was made, as statements about `r`. So the base ends as if it had advanced to the fork's environment itself,
  computed the fork's results and then its own, and a merge costs what the base did meanwhile, not what the fork
  changed:
  1. tables found over a source are added;
  2. derived rows and index filings, sources first: one the fork committed itself (every one of a table or index it
     settled in full), or one over a source row whose merged row differs from what the base read, stays the fork's; any other takes the base's, and stays pending only when the
     fork's own changes reached it. A table or index the fork never settled takes the base's state with every row the
     fork's changes may reach pending. The readers of each index row the replay changes are marked, as the base marked
     them when it filed. A part the base changed takes the base's revision when the fork committed nothing in its
     table, and otherwise changes at the fork's revision unless the fork changed it since;
  3. each result the fork did not store or find unchanged itself is installed, in the order the base wrote them, and
     each of its edges that may read differently now is marked (a marked or volatile dependency, another change
     revision than it saw, or a derived part with a row pending under it), then whatever reads a result so marked. A
     group is decided as a unit: its members are installed together, and none of them when the fork decided one itself;
  4. the base takes the fork's revision, environment, change log entries and index resolution.
- A fork not at its base's revision is not merged; the base advances instead.

## Failures

A failure is never a value. A failed memo keeps the reads it made, so an advance still reaches it, is never current, so
the next read tries again, and counts as changed at its revision, so a reader that saw it reruns once it clears.

## No eviction

The realm's graph keeps every result it computed (decided 2026-11-29; engines forget once demand ends, decided
2026-12-04, see Demand). A count limit that forgot values saved 16 MB on a 20k
resource chain, since edges, change revisions and the reverse index had to stay, and past it every read recomputed
what it forgot. Memory is kept down by fewer results per resource; forgetting that frees memory sized by bytes comes
only if a realm needs a memory bound.

## Concurrency

Queries run with no lock held, on `DeepStacks` for chains of any depth. A query runs once per revision however many
reads ask: a read that finds another computing it waits for that result, and a wait that would close a cycle of waits
is a cycle on the read's own stack, never a deadlock. Marking, clearing marks and storing happen under the graph lock
at the revision the work started at; a run overtaken by an advance stores nothing.

## Counters

`GraphWork` counts per kind of key: `read` (reads through the graph), `computed` (computes run), `cleaned` (dirty edges
checked), `dirtied` (edges marked) and `walked` (keys an evidence walk visited). Tests and realm telemetry state cost in
these steps instead of time.

## The check runtime's own store

`RealmCheckRuntime` keeps its own instance store beside the graph: `instances`, `groups` (the instances each resource
root discovered, and the realm wide ones) and `kept` (instances kept outdated because their rule's discovery did not
finish). It stays until the sync PR moves panel replies onto `CheckFindings` rows; that PR deletes all three and
publishes from the watch report (`watch.poll` in the check pass).

## Not proven

- Fewer results per resource: a realm chain keeps about 23 results per resource, and `Fact` and the `SubjectsOf` rows
  are half of them.
- Results only a removed resource could reach are never freed (no eviction); how much a realm grows from it under churn
  is measured by `cargo xtask check realm-scale`.
- A cycle candidate index, so a link that closes no cycle reruns no cycle check below it, for when a deep acyclic
  relation appears.
- The engine's use for stored values and mirrors: one recheck per tick as an advance plus its watches.
- Demand at engine scale: the cost of counting demand and of the grace queue with many players' keys.

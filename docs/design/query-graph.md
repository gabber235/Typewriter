# Query graph

`TrackedGraph` (`services/runtime/formula`, package `formula.graph`) is the incremental core the realm runs checks,
names and `dynamic()` on, and the engine will run watched formulas on ([live-data.md](live-data.md)). Its contract:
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
  input table keyed by `ValueLocation` (`AuthoredValues`), so an element added to a shared page is one new row.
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

- A fork is a separate graph at an environment one revision past its base, valid only while the base stays at that
  revision; then every read of the fork throws `StaleRevision`.
- Making a fork marks its **cone**: the base results that read the changed inputs. It copies nothing. A base result
  outside the cone without dirty edges is read as it is; any other is copied into the fork and cleaned there. The base
  is never marked by a fork.
- `merge(fork)` makes the fork's revision the base's next one, marks what the fork's changes reach, and keeps every
  result the fork computed.

## Failures

A failure is never a value. A failed memo keeps the reads it made, so an advance still reaches it, is never current, so
the next read tries again, and counts as changed at its revision, so a reader that saw it reruns once it clears.

## No eviction

The graph keeps every result it computed (decided 2026-11-29). A count limit that forgot values saved 16 MB on a 20k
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
- The engine's use: one recheck per tick as an advance plus its watches.

# Build graph

Which work can start once other work is done. It replaces the strict layer stack (2026-11-13): work with no path between it runs side by side, each node in its own thread and pull request. What each layer contains stays in the layer blocks of [closed-beta-roadmap.md](closed-beta-roadmap.md); this record decides order, needs, and status.

## Rules

- **Node ids** keep the layer numbers used across the records. A letter marks a part split from a layer (`10A`, `15w`); a `p` marks a layer's panel part (`9p`).
- **Start** from `features/v1` when the required code has merged. A single unmerged need can be a base only when all its changes are pushed and in final testing. Check that the branch includes every other need. Retarget after merge. An open PR alone tells us too little.
- **Needs** before the semicolon gate the first slice. A **finish** need gates the full outcome, so independent work can start earlier. A **demo** need gates only that example. If the plan changes the demo, record the replacement proof.
- **In game tests:** every node whose demo has a real player needs `G`, because layers are built test first and the first failing test is an in game test with a real client. That is every Paper node, from 3 on; only 1b and the panel only nodes run without it.
- **Panel** follow-ups wait for P. A feature can ship its own consumers in the same change (12 includes inspectors). Recheck the remaining panel work after it lands.
- **Estimates:** the needs of nodes that have no rough design yet (19 to 30, conversion) are guesses from what other records assign to them; their rough design settles them.

## Where work can start · 2026-12-22

Base `b0f7964685`. Local events landed in #602 through #607. Stored data and inherited configurations landed in #630 and #629. The finish edges below reflect the full demos and integration work.

| Work | First usable slice | What still gates completion |
| --- | --- | --- |
| **7 · recommended next** | Use 6’s transaction clock to prove an overdue timer fires once after restart. Reschedule it and prove the old deadline cannot also fire. | No open prerequisite. Commit the timer transition and pending work together. Complete each handler’s write with its work token. |
| 8 | Health and stored-input watches can start on 6. | [Clock reads](live-data.md#formula-changes) need 7. Prove a handler on another engine opens the source, receives the event via 9a, then releases demand when removed. |
| 13 | Bind variables, assign instance keys and test link rebinding. | Test reactions on book variables with 7 and integrate the [configuration uses](configurations.md#publication-and-evaluation) from 12 before testing inherited values per instance. Thin copies belong here. |
| 9a | Start fresh on v1 with [fixed destinations](live-data.md#routing). PR #582 is closed. | Prove two holders, a move after success and loss of the first reply across restart. |
| 9b | Start scoped draft reads, guarded writes and undo on 6. | Finish client actions and watches with 9a and 8. See the [combined plan](live-gameplay-and-editing.md). |
| 12 | Inherited configurations landed in #629. | Preserve the difference between unset and explicit values in 9b undo. |
| Collections | [Authored collections](collections.md) serve global search and pickers in #651. | Value collections and custom ordering remain proposals. |
| Panel | Finish P. | 2 and 4p then have their server prerequisites. 9p also needs 9b. |

## Graph

```mermaid
graph LR
  L0[0 base] --> L1[1 formula core]
  L0 --> L3[3 Paper runtime]
  L0 --> G[G in game tests]
  G --> L3
  L1 --> L1b[1b bind]
  L1 --> L4[4 events]
  L3 --> L4
  L4 --> L6[6 stored data]
  L1 --> L12[12 configurations]
  L4 --> L12
  L6 --> L7[7 time]
  L7 ==>|finish| L8
  L9a ==>|finish| L8
  L6 --> L8[8 mirrors, audiences]
  L1b --> L13[13 book variables]
  L4 --> L13
  L6 --> L13
  L6 ==>|finish| L12
  L7 ==>|finish| L13
  L12 ==>|finish| L13
  L3 --> L9a[9a delivery between engines]
  L6 --> L9a
  L4 --> L9a
  L9a ==>|finish| L9b[9b engine communication]
  L6 --> L9b
  L8 ==>|finish| L9b
  L1 --> L10A[10A space, text, ids]
  L6 --> L10A
  L8 --> L10A
  L10A --> L10B[10B items]
  L7 --> L10C[10C known ids, capture]
  L9b --> L10C
  L6 --> C[C collections]
  L12 --> C
  C --> L10C
  L10A --> L10C
  L1b --> L11[11 groups]
  L9a --> L11
  L6 --> L11
  L8 --> L11
  L10A -.-> L11
  L3 --> L14[14 packets]
  L4 --> L14
  L10A --> L14
  L14 --> L14b[14b per viewer entities]
  L6 --> L15[15 holds]
  L8 --> L15
  L10A --> L15
  L10B -.-> L15
  L14 --> L15w[15w wire displays]
  L15 --> L15w
  L4 --> L5[5 commands]
  L9a --> L5
  L6 --> L5
  L15 --> L5
  L7 --> L16[16 interactions]
  L8 --> L16
  L11 --> L16
  L15 --> L16
  L10A --> L16d[16d chat, dialogue]
  L12 --> L16d
  L14 --> L16d
  L16 --> L16d
  L1b --> L31a[31a book composition]
  L4 --> L31a
  L13 --> L31a
  L16 --> L31b[31b book stop]
  L31a --> L31b
  L5 -.-> L17[17 ways out]
  L10A --> L17
  L13 --> L17
  L15 --> L17
  L16 --> L17
  L16d -.-> L17
  L7 --> L18a[18a playhead, tracks]
  L10A --> L18a
  L15 --> L18a
  L16 --> L18a
  L10B --> L18b[18b camera]
  L14b --> L18b
  L15 --> L18b
  L18a --> L18b
  L16d --> L18c[18c scene ways out]
  L17 --> L18c
  L18b --> L18c
```

Thick arrows gate completion. Dotted arrows are demo needs. `G` is drawn only into 3, since every Paper node reaches it through 3; the tables list it on each node. Panel nodes, estimated nodes, and the conversion track are in the tables below.

## Nodes

### Built and in progress

| Node | What | Needs | Status |
| --- | --- | --- | --- |
| 0 | Agent harness and test review (#542, #543, #546) | none | built (2026-11-05) |
| 1 | Formula core (#560) | 0 | built (2026-11-11) |
| P | Panel redesign: look, motion, and behavior (#548, #549) | none | building |
| G | In game testing with real clients (#570, #574) | 0 | built (2026-11-20) |

### Non panel

| Node | What | Needs | Runs in | Status |
| --- | --- | --- | --- | --- |
| 1b | `bind`: a generic parameter derived from content (#566) | 1 | realm, codegen, engine admission | built (2026-11-16) |
| 3 | Paper runtime, sessions, `Engine` identity (#576) | 0, G | engine, realm | built (2026-11-21) |
| 4 | Events, keyed sources, subscriptions, local verdicts and chains, one-book conditions, session events and plugin activation | 1, 3, G | engine, realm, codegen | built (#602–#607, split from #580) |
| 6 | Typed stored places, lifetime and reset, portable transactions, engine outbox, tracked reads, maintained rules, shared test books and `engine.{engine}.changed` | 4, G | realm, engine, codegen | built (#630) |
| 7 | Time and reactions: `Due`, `Schedule`, `now`, `random`, `BoundPath` identity | 6, G | realm, engine, contract | roughly designed |
| 8 | Live mirrors, generic `Mirror<K, V>`, health, audiences, watched formulas, remote demand including sources with only remote handlers | 6, G; finish 7, 9a | engine, realm | approved |
| 9a | Engine inboxes, activation checks, caller bound actions and outcomes per destination | 3, 4, 6, G | engine, realm, contract | approved |
| 9b | Engine authoring, history, undo, publication visibility, targeting, typed actions and watches | 6, G; finish 8, 9a | realm, engine, contract | approved |
| 10A | Space, text, and ids: the `Location` family, `PlayerPosition` on 8’s mirror, `RichText`, domain types and formula lookup, Paper events with their fields, formula reads of upstream chain records by name (`on_block_break.location`), the layer 10 actions | 1, 6, 8, G | engine, realm, codegen | roughly designed |
| 10B | Items and generation: both generators, the shape lock, item components, `CustomData`, version layers | 10A, G | codegen, engine | roughly designed |
| 10C | Known ids and capture: `KnownIds` reports, their collection, the domain check using 6’s tracked reads, capture | 7, 9b, 10A, C, G | realm, engine | roughly designed |
| 11 | Groups, variables keyed by a group, `ContinueFor*`, the `GroupTrigger` action (from 4) | 1b, 6, 8, 9a, G; demo 10A (world group) | engine, realm, codegen | roughly designed |
| 12 | Catalog defaults, sparse patches, named uses, ordered sets, lazy `inherited`, managed overrides, configuration workspace and contributed inspectors | 1, 4, G; finish 6 | realm, engine, contract, codegen, panel | built (#629) |
| C | [Collections](collections.md) give search and pickers stable row keys. The realm filters authored rows with unsaved edits applied. | 6, 12 | realm, contract, codegen, panel | authored collections built (#651) |
| 13 | Book variables, `book` scope, thin instance copies, link rebinding and imports. Check inherited settings per instance | 1b, 4, 6, G; finish 7, 12 | realm, engine, codegen | roughly designed |
| 14 | Packets: `PaperWire`, wire sources and verdicts, version layers against Paper internals | 3, 4, 10A, G | engine, codegen | roughly designed |
| 14b | Base of per viewer entities: `FakeEntity` with spawn, move, remove, `lookThrough` | 14, G | engine | roughly designed |
| 15 | Holds: lifecycle, grace, adoption, priority, snapshots, input holds, and the displays without the wire (potion, boss bar, title, tab list) | 6, 8, 10A, G; demo 10B (spyglass) | engine, realm, codegen | roughly designed |
| 15w | Wire displays: sidebar and the action bar block | 14, 15, G | engine | roughly designed |
| 5 | Commands as holds, content commands, the wrap over other plugins, `/tw fire` | 4, 6, 15, 9a, G | engine, realm, codegen | roughly designed |
| 16 | Interactions core: steps, `StepRules`, `Running`, `Queued`, clashes, the queue, groups all or nothing, `Holder`, rejoin | 7, 8, 11, 15, G | realm, engine | roughly designed |
| 16d | Chat and dialogue: `ChatHold`, history, the hotbar wheel, key offers, `JumpLock`, the dialogue kinds | 10A, 12, 14, 16, G | engine | roughly designed |
| 17 | Ways out: `leavable`, `LeaveAsked`, leash, `HasAttributes`, `WayOut`, link fields as queries | 10A, 13, 15, 16, G; demo 5 (`/leave`), 16d (smith dialogue) | engine, realm, codegen | roughly designed |
| 18a | Scenes without the camera: `Playhead`, waits, `ScenePlaying`, potion, skip, and cue tracks, the layer 18 actions, `PlayerDamaged` | 7, 10A, 15, 16, G | realm, engine | roughly designed |
| 18b | Camera: `CameraHold`, segments and aim, the fake entity rig, `PaperEvents.own`, landing, `ClientLoaded`, the slots source | 10B, 14b, 15, 18a, G | engine | roughly designed |
| 18c | Scene ways out: `KeyWayOutEntry`, `NotReadyEntry`, `KeyOffer.press` | 16d, 17, 18b, G | engine | roughly designed |
| 31a | Book composition: conditions across instance paths and embeds, inlets, outlets, `EmbedBook`, rewiring at publish | 1b, 4, 13, G | realm, engine, contract | roughly designed |
| 31b | Book stop: `BookGone`, the stop, `Queued.gaveUp` | 16, 31a, G | engine, realm | roughly designed |

### Panel

Each waits on `P`, and none blocks a non panel node.

| Node | What | Needs | Status |
| --- | --- | --- | --- |
| 2 | Var editor: plain and formula toggle, formula text editor, `WatchFormula`, type picker, template editor | 1, P | roughly designed |
| 4p | Creating event entries: one palette choice per allowed event ("On block break" creates `EventEntry<BlockBreak>`), or a type argument question during creation; until then a creator cannot author a trigger in the panel (node 4 PR, known issues; [events-and-handlers.md](events-and-handlers.md)) | 4, P | open |
| 6p | Variable editor, `WatchGuards`, the refused row | 2, 6 | roughly designed |
| 7p | Reaction and schedule editors | 2, 7 | roughly designed |
| 9p | Target picker, watches, actions in both directions, registered views, individual outcomes and publication progress | 9b, P, G | approved |
| 10p | Domain value picker, per type editors, the Capture button | 2, 9p, 10C, G | roughly designed |
| 12p | Remaining editor work after #629, including formula editing via 2. Verify grouping, nullable controls and item summaries against the merged inspector before scheduling | 2, 12 | open |
| 13p | Book variable type picker and instance editor | 2, 13 | open |
| 31p | The embed node with inlet and outlet slots | 2, 31a | open |

### Estimated

| Node | What | Needs (guessed) | Status |
| --- | --- | --- | --- |
| 19 | Debug and inspect (mostly beta panel views) | 6, 8, 9b, 10A, 15, 16, P | open |
| 20 | Assets and resource packs | 3, 9b, 10A, G | open |
| 21 | NPCs and entities | 8, 10B, 11, 14b, 15, 16, 20, G | open |
| 22 | Regions and world rules; shape editing comes with 25 | 4, 8, 10A, G | open |
| 23 | Quests, objectives, compass and quest item | 5, 8, 15, 16, 17, G | open |
| 24 | Extension platform | 1, 4, 8, G | open |
| 25 | In game editor tools: waiting modes, handles, highlights, going to a value | 9b, 10A, 10C, 14, 15, G | open |
| 26 | Road network | 21, 25, G (20 via 21) | open |
| 27 | Visibility; may fold into 21 | 21, G | open |
| 28 | Migrations; its panel part needs 2 | 6, 7, 11, 13, 16, 31a | open |
| 29 | Importer 0.9: a skeleton first, then one converter per legacy kind once its target node is built | 9b (skeleton), then per kind | open |
| 30 | Production realm mode | 9b, 20, 26, 28 | open |

Conversion track: weather, freeze time, and experience displays (15); Vault and PlaceholderAPI (24); RPGRegions (22, 24); Citizens (16, 21, 24); MythicMobs (18b, 21, 24); entity rest (21, 25); quest path objective (23, 26).

## Completion waves

These are dependency depths, not batches to launch together. Start a node when its own inputs exist. Count every start and finish edge, exclude optional demos and treat current open branches as unfinished. The last column is provisional. The importer row covers only the skeleton.

| Depth | Core and gameplay | Panel | Estimated |
| --- | --- | --- | --- |
| Merged | 0, 1, G, 1b, 3, 4, 6 | — | — |
| 1 | 7, 9a, 12 | P | — |
| 2 | 8, 13 | 2, 4p | — |
| 3 | 9b, 10A, 11, 31a | 6p, 7p, 12p, 13p | 24 |
| 4 | 10B, 10C, 14, 15 | 9p, 31p | 20, 22, 29 |
| 5 | 14b, 15w, 5, 16 | 10p | 25 |
| 6 | 16d, 17, 18a, 31b | — | 19, 21, 28 |
| 7 | 18b | — | 23, 26, 27 |
| 8 | 18c | — | 30 |

The path through 8, 10A, 15, 16, 18a, 18b and 18c waits on both 7 and 9a at its head. The book path joins 7 and 12 at 13, continues to 31a and meets 16 at 31b. The world-group demo for 11, spyglass demo for 15 and command and dialogue demos for 17 need their dotted predecessors even where the implementation depth is the same.

## What the split changed (2026-11-13)

- **Moved:** `bind` from 11 into 1b, because 11, 13, and 31a all use it and it needs only the formula core. `Watched<T>` and formula starts from 7 into 8, because `Watched<T>` is a `Live`. `KnownIds`, search, the domain check, and capture from 10A into 10C, because only they need 9; domain values are pure and engines bind them without `KnownIds` ([domains.md](domains.md#7-the-checker-types-the-formula)). The base of per viewer entities from 18 into 14b, so NPCs (21) do not wait on scenes. The slots source from 14 into 18b, its first user, so 14 needs no items.
- **Split:** 15 into holds with Paper displays and 15w with the wire displays; 16 into the interactions core and 16d chat and dialogue; 18 into 18a, 18b, and 18c; 31 into composition (31a) and the stop (31b); every layer's panel part into its own `p` node.
- **Dropped needs:** 9 on 2 (no `Var` or formula editor in engine communication); 12 on 11 and 2 (configurations use no groups; the editor is 12p); 15 on 12 (holds use no configuration); 17 on 14 and 12 (the leash uses Paper's API); 14 on all of 10 (only `RichText` and `Position` from 10A); 5 on 14.
- **Moved (2026-11-22, node 4 planning):** event delivery between engines from 4 into 9; the stored changes route into 6; book conditions one book deep from 31a into 4; configured events into 4, where `Tick` first uses them (renamed subscribed events on 2026-11-23); the `GroupTrigger` action from 4 into 11, because it needs groups; creating event entries in the panel into a new panel node 4p, because node 4 makes `EventEntry<E>` the only way to author a trigger and the palette cannot fill `E`; formula reads of upstream chain records by name into 10A, the first node whose events carry fields worth reading. 9 split into 9a (delivery between engines, needs only 3 and 4) and 9b (the rest, which needs 6 and 8); 9 is not on the longest chain, so only 9a moves up.
- **Added needs:** 13 on 1b and 4; 16 on 7 (`now` and `StepContext.elapsed`); 16d on 12 (dialogue configurations) and 14 (`ChatSent` on the wire); 17 on 13 (`PublishScope` link queries) and 10A; 18a on 7 (`WaitDue` is a `Due`); 31a on 1b.

## Open

- Each split node's plan shapes its demo from the original layer demo; the original layer demos stay in the roadmap as the goal of all its parts together.
- The needs of the estimated nodes, and the per kind edges of 29.

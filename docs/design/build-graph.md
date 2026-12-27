# Build graph

Which work can start once other work is done. It replaces the strict layer stack (2026-11-13): independent work can run side by side. Several PRs can deliver one node, and a shared change can serve several nodes. What each layer contains stays in the layer blocks of [closed-beta-roadmap.md](closed-beta-roadmap.md); this record decides order, needs, and status.

## Rules

- **Node ids** keep the layer numbers used across the records. A letter marks a part split from a layer (`10A`, `15w`); a `p` marks a layer's panel part (`9p`).
- **Start** from `features/v1` when the required code has merged. A single unmerged need can be a base only when all its changes are pushed and in final testing. Check that the branch includes every other need. Retarget after merge. An open PR alone tells us too little.
- **Needs** before the semicolon gate the first slice. A **finish** need gates the full outcome, so independent work can start earlier. A **demo** need gates only that example. If the plan changes the demo, record the replacement proof.
- **Test first.** Prove each behaviour once at the lowest layer that can observe it without mocks. Prefer unit tests, then integration, then end to end. A node needs `G` for claims only a real Minecraft client can verify. A demo involving a player can still begin with a unit test.
- **Panel** follow-ups wait for P. A feature can ship its own consumers in the same change (12 includes inspectors and 9p has player controls). Recheck the remaining panel work after it lands.
- **Estimates:** the needs of nodes that have no rough design yet (19 to 30, conversion) are guesses from what other records assign to them; their rough design settles them.

## Where work can start · 2026-12-25

At `b08687e1b2` on `features/v1`, the [live gameplay and editing foundation](live-gameplay-and-editing.md#implementation-and-first-failing-tests) is merged. The remaining work can use these capabilities directly.

| Work | First usable slice | What still gates completion |
| --- | --- | --- |
| **10A · recommended next** | Define space, text and identifiers. Build player position on the live values from 8. | All start needs have landed. Items, packets and holds can follow independently. |
| 11 · being built | Conditions on links and entries (#688), then inputs, a chain without a player, and Continue For Each Member. After that, variables with keys and fields. | Nothing. Both halves are [designed](closed-beta-roadmap.md). |
| 13 | Bind book variables, assign instance keys and test link rebinding and inherited settings against #629. | Node 7 supplies requirements and variable events. Thin copies belong to 13. |
| Panel | Player controls shipped in #671 alongside the engine work. | The redesign P still gates 2, 4p and the remaining 9p work. |

### What landed together

- **7.** Formula operations and time (#637, #638, #640), requirements, choices and variable events (#641–#643, #655), deadlines, recurrence and live choices (#673–#676) landed with the Calendar Event picker (#677).
- **8 and 9a.** Local values and audiences (#654) and fixed destinations (#649) underpin cross-engine observation (#670). A remote reader can open a source with no local handler. An uncertain reply after restart returns `Unknown`. Clock-based watches landed with 7 in #638, where `OBSERVE-25` proves them for an audience on another engine.
- **9b and 9p.** Guarded saves and undo (#657), publication reports (#670) and player controls (#671) cover the shared editing path. A panel pick does not implement an engine saving a captured value into a typed field (10C). Verify target-specific publication progress in 9p.
- **19.** Decision history and cursor reads landed in #672. Inspection defaults to denied. Access policy and the X-ray UI remain open. Real Holds (15), shared recording and playback (18), camera controls (18b) and in-game tools (25) still need their own work.
- **C.** [Authored collections](collections.md) landed in #651. [Node 10](node-10.md#delivery-and-evidence) adds typed value rows. Node 7 overlaps chain and formula work but supplies no field-address prerequisite for 10C.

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
  L10A ==>|finish| L10B[10B items]
  L10C[10C typed reports and field edits]
  L10B ==>|finish item actions| L10C
  L9b --> L10C
  L6 --> C[C collections]
  L12 --> C
  C --> L10C
  L10A ==>|finish| L10C
  L1b --> L11[11 shared data and addressing]
  L7 --> L11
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
| 7 | Formula time and calendars, requirements, repeatable choices, variable events, deadlines and recurrence, in slices [7a to 7j](node-7.md#delivery-and-evidence) | 6, G | realm, engine, contract | built (#637 through #676, see above) |
| 8 | Local and remote live values, formula changes, audiences and shared source demand | 6, G; finish 9a | engine, realm | built (#654, #670) |
| 9a | Fixed destinations, claim and activation checks, retries and per-destination outcomes | 3, 4, 6, G | engine, realm, contract | built (#649) |
| 9b | Guarded saved edits, receipts, undo, publication reports, actions and watches | 6, G; finish 8, 9a | realm, engine, contract | built (#657, #670, #671) |
| 10A | [Minecraft values](node-10.md), recursive formulas, spatial library, text, keys, live position, producer outputs and gameplay independent of items | 1, 6, 8, G | engine, realm, codegen | design for review |
| 10B | Open Item implementations, components, coverage, Paper adapters, version conversion and item-dependent events and actions | G, finish 10A shared values | codegen, engine | design for review |
| 10C | Typed reports, value collections, validation and guarded server edits | 6, 9b, C, G, finish 10A values and 10B for item actions | realm, engine | design for review |
| 11 | Shared data and addressing: chains with inputs and conditions, then variables with keys, fields, `Id` and `drop` | 1b, 6, 7, 8, 9a, G; demo 10A | engine, realm, codegen, panel | designed, first half building (#688) |
| 12 | Catalog defaults, sparse patches, named uses, ordered sets, lazy `inherited`, managed overrides, configuration workspace and contributed inspectors | 1, 4, G; finish 6 | realm, engine, contract, codegen, panel | built (#629) |
| C | [Collections](collections.md) give search and pickers stable row keys. The realm filters authored rows with unsaved edits applied. | 6, 12 | realm, contract, codegen, panel | built (#651, authored rows) |
| 13 | Book variables, `book` scope, thin instance copies, link rebinding and imports. Check inherited settings per instance | 1b, 4, 6, G; finish 7, 12 | realm, engine, codegen | roughly designed |
| 14 | Packets: `PaperWire`, wire sources and verdicts, version layers against Paper internals | 3, 4, 10A, G | engine, codegen | roughly designed |
| 14b | Base of per viewer entities: `FakeEntity` with spawn, move, remove, `lookThrough` | 14, G | engine | roughly designed |
| 15 | Holds: lifecycle, grace, adoption, priority, snapshots, input holds, and the displays without the wire (potion, boss bar, title, tab list) | 6, 8, 10A, G; demo 10B (spyglass) | engine, realm, codegen | roughly designed |
| 15w | Wire displays: sidebar and the action bar block | 14, 15, G | engine | roughly designed |
| 5 | Commands as holds, content commands, the wrap over other plugins, `/tw fire` | 4, 6, 15, 9a, G | engine, realm, codegen | roughly designed |
| 16 | Interactions core: steps, `StepRules`, `Running`, `Queued`, clashes, the queue, `Holder`, rejoin. To be rethought as a whole before it is built, with [several players in one interaction](interactions.md#several-players-in-one-interaction) | 7, 8, 11, 15, G | realm, engine | roughly designed |
| 16d | Chat and dialogue: `ChatHold`, history, the hotbar wheel, key offers, `JumpLock`, the dialogue kinds | 10A, 12, 14, 16, G | engine | roughly designed |
| 17 | Ways out: `leavable`, `LeaveAsked`, leash, `HasAttributes`, `WayOut`, link fields as queries | 10A, 13, 15, 16, G; demo 5 (`/leave`), 16d (smith dialogue) | engine, realm, codegen | roughly designed |
| 18a | Scenes without the camera: `Playhead`, waits, `ScenePlaying`, potion, skip, and cue tracks, the layer 18 actions, `PlayerDamaged` | 7, 10A, 15, 16, G | realm, engine | roughly designed |
| 18b | Camera: `CameraHold`, segments and aim, the fake entity rig, `PaperEvents.own`, landing, `ClientLoaded`, the slots source | 10B, 14b, 15, 18a, G | engine | roughly designed |
| 18c | Scene ways out: `KeyWayOutEntry`, `NotReadyEntry`, `KeyOffer.press` | 16d, 17, 18b, G | engine | roughly designed |
| 31a | Book composition: conditions across instance paths and embeds, inlets, outlets, `EmbedBook`, rewiring at publish | 1b, 4, 13, G | realm, engine, contract | roughly designed |
| 31b | Book stop: `BookGone`, the stop, `Queued.gaveUp` | 16, 31a, G | engine, realm | roughly designed |

### Panel

These rows track remaining panel work. P gates that work directly or through 2. A feature can already have shipped some controls.

| Node | What | Needs | Status |
| --- | --- | --- | --- |
| 2 | Var editor: plain and formula toggle, formula text editor, `WatchFormula`, type picker, template editor | 1, P | roughly designed |
| 4p | Creating event entries: one palette choice per allowed event ("On block break" creates `EventEntry<BlockBreak>`), or a type argument question during creation; until then a creator cannot author a trigger in the panel (node 4 PR, known issues; [events-and-handlers.md](events-and-handlers.md)) | 4, P | open |
| 6p | Variable editor, `WatchGuards`, the refused row | 2, 6 | roughly designed |
| 7p | Requirement, deadline and schedule editors. Check what remains after the Calendar Event picker in #677. | 2, 7 | partial (#677 merged) |
| 9p | Player targeting, consent, picks, watches, actions and individual outcomes shipped in #671. Check publication progress for the intended targets and integrate with P. | 9b, P, G | partial (#671) |
| 10p | Nested formula editing, rich picker rows, value editors and primary and alternative actions | 2, 4p, 9p, 10C, G | design for review |
| 12p | Remaining editor work after #629, including formula editing via 2. Verify grouping, nullable controls and item summaries against the merged inspector before scheduling | 2, 12 | open |
| 13p | Book variable type picker and instance editor | 2, 13 | open |
| 31p | The embed node with inlet and outlet slots | 2, 31a | open |

### Estimated

| Node | What | Needs (guessed) | Status |
| --- | --- | --- | --- |
| 19 | Debug and inspect. Decision history and cursor routes shipped in #672. Access policy, X-ray UI and hold clash records remain. | 6, 8, 9b, 10A, 15, 16, P | partial (#672) |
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

These are dependency depths, not batches to launch together. Start a node when its own inputs exist. Count every start and finish edge, exclude optional demos and treat current open branches as unfinished. Partial rows count only their unfinished scope. The last column is provisional. The importer row covers only the skeleton.

| Depth | Core and gameplay | Panel | Estimated |
| --- | --- | --- | --- |
| Merged | 0, 1, G, 1b, 3, 4, 6, 7, 8, 9a, 9b, 12, C | — | — |
| 1 | 10A, 11, 13 | P | 24, 29 |
| 2 | 10B, 14, 15, 31a | 2, 4p, 9p | 20, 22 |
| 3 | 10C, 14b, 15w, 5, 16 | 6p, 7p, 12p, 13p, 31p | — |
| 4 | 16d, 17, 18a, 31b | 10p | 19, 21, 25, 28 |
| 5 | 18b | — | 23, 26, 27 |
| 6 | 18c | — | 30 |

The longest remaining gameplay path runs through 10A, 15, 16, 18a, 18b and 18c. Interaction work at 16 also needs 7 and 11. Book composition follows 13 into 31a and joins 16 at 31b. The kill demo for 11, spyglass demo for 15 and command and dialogue demos for 17 need their dotted predecessors even where the implementation depth is the same.

## What the split changed (2026-11-13)

- **Moved:** `bind` from 11 into 1b, because 11, 13, and 31a all use it and it needs only the formula core. `Watched<T>` and formula starts from 7 into 8, because `Watched<T>` is a `Live`. `KnownIds`, search, the domain check, and capture from 10A into 10C, because only they need 9; domain values are pure and engines bind them without `KnownIds` ([domains.md](domains.md#7-the-checker-types-the-formula)). The base of per viewer entities from 18 into 14b, so NPCs (21) do not wait on scenes. The slots source from 14 into 18b, its first user, so 14 needs no items.
- **Split:** 15 into holds with Paper displays and 15w with the wire displays; 16 into the interactions core and 16d chat and dialogue; 18 into 18a, 18b, and 18c; 31 into composition (31a) and the stop (31b); every layer's panel part into its own `p` node.
- **Dropped needs:** 9 on 2 (no `Var` or formula editor in engine communication); 12 on 11 and 2 (configurations use no groups; the editor is 12p); 15 on 12 (holds use no configuration); 17 on 14 and 12 (the leash uses Paper's API); 14 on all of 10 (only `RichText` and `Position` from 10A); 5 on 14.
- **Moved (2026-11-22, node 4 planning):** event delivery between engines from 4 into 9; the stored changes route into 6; book conditions one book deep from 31a into 4; configured events into 4, where `Tick` first uses them (renamed subscribed events on 2026-11-23); the `GroupTrigger` action from 4 into 11, now Continue For Each Member; creating event entries in the panel into a new panel node 4p, because node 4 makes `EventEntry<E>` the only way to author a trigger and the palette cannot fill `E`; formula reads of upstream chain records by name into 10A, the first node whose events carry fields worth reading. 9 split into 9a (delivery between engines, needs only 3 and 4) and 9b (the rest, which needs 6 and 8); 9 is not on the longest chain, so only 9a moves up.
- **Added needs:** 13 on 1b and 4; 16 on 7 (`now` and `StepContext.elapsed`); 16d on 12 (dialogue configurations) and 14 (`ChatSent` on the wire); 17 on 13 (`PublishScope` link queries) and 10A; 18a on 7 (`WaitDue` is a `Due`); 31a on 1b.

## Open

- Each split node's plan shapes its demo from the original layer demo; the original layer demos stay in the roadmap as the goal of all its parts together.
- The needs of the estimated nodes, and the per kind edges of 29.

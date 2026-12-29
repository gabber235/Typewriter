# Design records

Living records of design decisions, one file per workstream. The vision (`docs/vision/`) says what Typewriter should be; these records say how it will work and in what order it gets built. Worktrees that implement a part read the matching record first.

Read `overview.md` first; it introduces the seven primitives. Use the [build graph](build-graph.md) for merged work, starting points and completion dependencies. A record describes the goal, so a sentence in it is no proof that something is built. The build graph says for each node whether it is in V1, built but not merged, or designed. It is the one place that tells in full what of [node 11](build-graph.md#node-11) exists: chains with inputs, and variables with keys and fields. The [roadmap](closed-beta-roadmap.md) describes the combined demos.

| File | Covers |
| --- | --- |
| [node-10.md](node-10.md) | Minecraft values, nested formulas, chain outputs, server reports, field edits and end-to-end proof. Merged in #684, except selective book distribution |
| [live-gameplay-and-editing.md](live-gameplay-and-editing.md) | Implementation plan for live values, actions, draft tools, inspection and shared rehearsal. Live values, delivery, saved edits, watches and player controls are merged. Tools that take over controls and shared rehearsal are not |
| [overview.md](overview.md) | The seven primitives on one page and how they fit together |
| [events-and-handlers.md](events-and-handlers.md) | Events, sources, demand, handlers, verdicts, threads, chains, commands |
| [stored-data.md](stored-data.md) | Identities, stored values, changes, transactions, variables, requirements, Due |
| [node-7.md](node-7.md) | Time, requirements on variables, the formula library, durable events and their delivery order |
| [live-data.md](live-data.md) | Mirrors, audiences, objectives, sessions, routing, multi server behavior, checks |
| [overrides.md](overrides.md) | A variable or a thing of the game that reads as something else for a while: the Override entry, the saved, current and overridden value, events, layers and what replaces Holds. Accepted, not built |
| [interactions.md](interactions.md) | Runtime, interactions and steps, scenes, NPC scope, preview. Do not build from it: interactions are designed again as a whole |
| [scenes.md](scenes.md) | Do not build from it yet, scenes are designed again together with interactions. Scenes end to end: the shared playhead, tracks, camera kinds, the fake entity rig, landing, preparation waits, skip, cues, and the key way out |
| [dialogue.md](dialogue.md) | Do not build from it yet, dialogues are designed again together with interactions. Who owns the chat, with history on top, the hotbar wheel, key offers, and the option dialogue end to end |
| [capture.md](capture.md) | Copying a value from a player into a field: the full flow, and custom events |
| [generated-types.md](generated-types.md) | Item records and their Paper adapters, written by a Gradle task from the reviewed file `items.shapes`, which the build checks against the game schema. Entity data is not built |
| [collections.md](collections.md) | One keyed source for search, pickers, lists and computed rows: what an extension writes, where filtering runs, scrolling and live updates |
| [domains.md](domains.md) | Types whose valid values live elsewhere (worlds, items, plugin ids): the full flow from code to player |
| [book-composition.md](book-composition.md) | Imports, reusable books with their uses, inlets and outlets, conditional books, and the order of work. Accepted; only the condition of one book and the list of imports are built |
| [formula-language.md](formula-language.md) | Formulas, `Var<T, C>`, `dynamic()`, contexts, definitions, books, type checking |
| [query-graph.md](query-graph.md) | The incremental graph the realm checks on: edges, marking and clean, cycle groups, tables, indexes, watches, forks |
| [configurations.md](configurations.md) | Catalog defaults, sparse patches, ordered sets, contextual inheritance and inspector contributions. |
| [commands.md](commands.md) | Commands a player has for a while, one shared tree with a tree per player, content commands, and clashes with other plugins |
| [packets.md](packets.md) | Packets as sources on Typewriter's own wire, Paper's API first, and why not PacketEvents |
| [migrations.md](migrations.md) | Migration hook, pending migrations, the developer migrator, the 0.9 importer |
| [minecraft-types.md](minecraft-types.md) | Minecraft value types: space (world, vectors, rotation, locations, positions) and items |
| [engines.md](engines.md) | Bridges; engine communication summary |
| [plugin-integrations.md](plugin-integrations.md) | Plugin availability and activation of extension parts |
| [game-verification/README.md](game-verification/README.md) | Normal-time checks with a real game client |
| [realm-rollout.md](realm-rollout.md) | How a Realm keeps its hosts on one deployment: members, the target, per member convergence, the stage barrier and health gate, and hosts that leave or join mid rollout |
| [authoring-writes.md](authoring-writes.md) | How any client (panel, engine, MCP service) writes authored state: actor, generic SDK, generated helpers |
| [panel-engine-communication.md](panel-engine-communication.md) | Panel and engine communication: scenarios, target choice, emit actions, engine reports, results |
| [glossary.md](glossary.md) | Every type and term, one line each |
| [closed-beta-roadmap.md](closed-beta-roadmap.md) | What each layer contains and demos, and the decisions behind the plan toward the closed beta |
| [build-graph.md](build-graph.md) | Which work can start once other work is done: nodes, their needs, waves, and status |

The topic files describe the current design only. Each ends with what is still open or not proven. The roadmap and panel-engine-communication.md keep the record format below.

Those records have four sections:

- **Decided**: agreed with a maintainer; build on it.
- **Unreviewed input**: research and agent output not yet reviewed; never treat it as a decision.
- **Draft**: proposals under discussion.
- **Open**: questions that still need an answer.

# Panel and engine communication

> Scenarios confirmed in October 2026. Most of the [revised design](#two-way-editing) is in V1: actions, watches, following a player, guarded edits and filling a field from the game. Activities that take over controls, rehearsal and recording are not built. Where this record says Hold, read [what replaces one](overrides.md#what-replaces-a-hold). The inventory is historical research.

Everything where a panel client (browser tab, desktop app, mobile app) and engines talk to each other, in either direction, and how a presentation declares such an action. Related: [engines.md](engines.md), [authoring-writes.md](authoring-writes.md), [live-data.md](live-data.md#session).

## Decided

- Requirements come before design: no mechanism (request events, acknowledgements, target choice) is decided until the scenarios are confirmed.
- The record lives in `docs/design/` (project rule) and is committed when the topic is finished.

### Scenarios (confirmed 2026-10-31, phase 1 gate)

Tags are the milestones defined in [closed-beta-roadmap.md](closed-beta-roadmap.md): alpha, beta, after, someday. Hard cases first in each group.

Scope rule: a scenario belongs here only when the panel and an engine talk to each other (directly or through the realm on an engine's behalf). Panel to realm only flows (publishing, hot reload, others' edits, general product facts) are out of scope.

**A. Scenes, preview, record**

- A1 (beta, with basic recording earlier) Edit a cinematic in Minecraft and the panel together. Creators can arm separate tracks, record against one shared playhead, review and commit a take. Every participant sees changes. A move interrupts capture and preserves accepted work.
- A3 (after) Preview a step, dialogue, or scene for a chosen player without changing their real progress, and stop it from the panel or in game.

**B. Inspect and debug**

- B1 (beta) Watch one player live: their running interactions, steps, holds, and stored values, updating as they play. Hard: the player switches servers; the player is offline (last known state).
- B2 (beta) Live formula values: a formula field shows its value for a chosen player right now.
- B4 (beta) Online players and "who is in spawn" (audiences, regions) live in the panel.
- B7 (beta) Live inspect an NPC and edit a field in place.

**C. Capture and in game tools**

- C1 (alpha) Capture a field from the game: position, held item, looked at block, a region corner. Works from the panel button and from in game, with no panel open; uses the newest content.
- C2 (alpha) Pick in the world: select an NPC, a block, a region by looking at it or with a held tool.
- C3 (alpha) In game editors with handles drawn by the server (no client mod): road network, region shapes, with undo and redo and many writes.
- C4 (beta) Other creators in game see edit previews with name tags.
- C5 (open: no clear use case yet; tag it when one appears) Capture a list of things at once, for example every block in a selection.
- C6 (alpha) Go to a captured value: teleport the player there, or highlight the block or region in game.

**D. Act on players and choose the target**

- D1 (alpha) Choose the target player: any online player; the choice is remembered in the user's settings, so web, desktop and mobile share it. No account link needed.
- D2 (alpha) Teleport, give an item, run an entry or a single step on the target, with feedback in the panel and in game.
- D3 (alpha) Explain why an action is unavailable (target offline, no engine can do it, no permission, production realm, content blocked, checking, publishing, applying): the button is disabled with the reason as a tooltip.
- D4 (beta) Link Minecraft accounts to a Typewriter user, started from the panel or from in game. An extra that joins the two identities for presence (B4, C4 name tags) and per user team permissions in game; nothing in alpha depends on it.
- D5 (alpha) In game tools without a link: a server permission (for example `typewriter.edit`) gates them; the engine writes as its service principal with `initiated_by` naming the Minecraft player, so history shows the player. A creator's panel and in game edits show as two authors until D4.

**F. Engine knowledge**

- F1 (alpha) Editors know the server: materials, sounds, particles, worlds, plugin ids from the engines that run the book; version aware; work from the last report when no engine is online.
- F2 (after) Sound preview played in the panel itself (needs vanilla and resource pack sound files). Playing a sound to the target player in game is a D2 action.

**G. Failure and topology**

- G1 (alpha) An engine is offline, restarts, or the player moves between servers during a long action: the action in progress is cancelled with a clear reason; finished work is kept.
- G2 (alpha) The realm is offline or the cloud is offline: actions fail with a clear reason (D3) and the game keeps running its content. Editing during a cloud outage is after.
- G3 (alpha) Several engines and engine kinds run one realm; the panel engine runs next to the realm.
- G4 (beta, decided 2026-11-04) Same host shortcut: when engines, or engines and the realm, run on the same host, the host carries their traffic locally instead of over NATS. Engines and the realm do not notice. It covers most traffic, not only panel and engine communication: stored data sync saves the most, and it includes the `observations` bucket. Alpha requirement either way: no contract or API assumes NATS, so the shortcut needs no engine or realm change.

**H. After the closed beta, and team permissions**

- H1 (after) Panel engine tutorials that react to what the user configured, installable from the docs.
- H2 (after) An MCP or AI assistant that triggers actions; its reads and writes are covered by authoring writes.
- H3 (beta) Team permissions decide who may act on which player; comes with paid team management and D4.

## Unreviewed input

### Vision requirements (agent research)

The vision covers little of this topic directly. Requirements it does state:

- Visual configuration, not scripting; every panel action works on mobile and by keyboard alone (README.md:9; panel.md:10-11,36-37).
- Edits feel roughly live: publish after about five seconds, "publish now" skips the wait, running interactions swap to new content immediately (publication.md:9,17,20,50,52).
- Content and player data live only on the realm (topology.md:36-44). The realm is not a gateway: live traffic goes directly between engines through engine inboxes (live-data.md, Routing); only what the realm owns goes through the realm.
- Web clients now, desktop later, mobile apps long term (panel.md:33-35).
- One realm drives many engines; each engine gets only the content its capabilities support; the catalog is filtered by every engine running a book (topology.md:56,63; publication.md:28; engines.md:14).
- The panel engine runs next to the realm with the panel user as its player; tutorials react to what the user configured (engines.md:39-43).
- Panel accounts link to game accounts; capture from a default protagonist or one picked from the online list (panel.md:18; formulas.md:310).
- View and edit a protagonist's stored data, also offline, as if the protagonist wrote it, through the realm's transactional checks (data-storage.md:7-16,62,104-108,138).
- The panel can start interactions as an outside world start (interactions.md:27,164).
- Development realms play content; production realms have no visible or editable entries (realm-modes.md:10-11).
- Live formula values for a specific protagonist; where a stored value came from; live updates when what a player points to changes (panel.md:16,38; formulas.md:310,337; data-storage.md:33,106).
- Diagnostics before a step starts (hold clashes) and publication blocked on errors (interactions.md:110; publication.md:24).
- Protagonists keep playing during a cloud outage (topology.md:46). Slightly stale reads across engines are acceptable (data-storage.md:112).
- An AI assistant and MCP access later (ai.md:12-13,30-31).

Vision ambiguities for this topic: where the panel engine runs (engines.md:31 versus :41); several engine kinds per book (publication.md:28 versus engines.md:60); stored data edits in production; whether the panel engine counts toward the multi server add on; "Minecraft account" linking versus engine neutral naming; the catalog when no engine is online; whether creators can edit during a cloud outage.

Not covered by the vision: recording, in game tools, preview of a chosen entry for a chosen protagonist, step debugging and tracing, testing without real players, concurrent editing, permissions for acting on players, the linking flow, acting on the world beyond data edits, addressing a specific engine.

### Precedent (agent research, partly unverified)

Use cases from other tools that the inventory lacks:

- Select a region with a visual handle in the world (WorldEdit CUI), drawn by the server when no client mod exists (WorldEditSUI, WorldEditDisplay).
- Preview a step or scene on a chosen player without changing live state.
- Live inspect an entity or NPC and edit a field in place (Godot remote scene tree).
- Follow another author's view (Figma follow mode).
- Live player positions on a panel map with hiding rules (BlueMap).
- Run one command or step on a chosen player from the panel (Denizen `/ex`).
- Simulate several players in a test (Roblox Server and Clients).
- Show which engine is down before an action is sent (Pterodactyl handshake errors).
- Explain why an action is not allowed (Axiom `/whynoaxiom`).

Lessons: selection by looking or a held tool works; explicit instance pickers work; drafts private until committed work. Direct browser to game server sockets break behind TLS and firewalls (Pterodactyl); mode switches that silently change what runs confuse (Roblox drafts versus Team Test, Bedrock Editor); recording that disturbs other clients hurts (Unreal Take Recorder with Multi User); slow play mode entry hurts (Unity); large payloads hit transport limits (Axiom, 32 KB custom payloads).

### What users saw in October 2026 (agent research, before #671 and #684 added online players, live values, capture and server aware pickers)

Current panel: the connection shows only as status. Realm online dots and a realm offline veil (`features/realms/presentation/realm_suspension.dart:121-225`), the changes of the realm with publish state (`realm_changes.dart`), conflict review against saved realm values (`authoring_conflict_notice.dart:18-45`), realm backed search, the services topology graph (hosts, realms, engines, connected or offline: `services_graph.dart:33,157-234`), server registration by token, and realm commands from authored presentations. Presence heartbeats are sent but never displayed (`organization_presence.dart:42-80`). No capture, no live game data, no online players, no version aware editors.

Legacy panel behavior users rely on that the current panel lacks:

1. In game capture into a field (position, item, cinematic recording over the selected segment's frames), publishing first so the server captures the latest content (`legacy/app/lib/widgets/inspector/headers/content_mode_action.dart:56-119`).
2. Writer presence: who is online, and avatars on the page, entry, field, and segment someone edits (`legacy/app/lib/widgets/components/app/writers.dart:25-173`).
3. Live sync of other users' edits as they happen (`legacy/app/lib/models/communicator.dart:176-235`).
4. Version aware editors: materials flagged unavailable on the connected server's version (`legacy/app/lib/widgets/inspector/editors/material.dart:41,327`).
5. Joining from in game with `/typewriter connect` (`legacy/app/lib/pages/home_page.dart:32-47`).
6. Sound preview in the panel (from mcmeta, not the server) and a manual Reload Data button.

### Use case inventory (agent research)

Direction: panel to engine (P to E), engine to panel (E to P), engine writes the realm while the panel watches (E to R). Milestones live on the scenarios below; the Scenario column names the scenario that covers each row (out: outside this topic's scope; dropped: removed in review).

| Group | Use case | Direction | Timing | Scenario |
| --- | --- | --- | --- | --- |
| Capture and pick | Capture a field (position, held item) from a player | P to E to R | one shot, or a short mode | C1 |
| Capture and pick | Capture started in game, no panel | E to R | one shot | C1 |
| Capture and pick | Pick a block by looking at it; pick road nodes | P to E to R | long running | C2 |
| Capture and pick | Pick the target player | P | query | D1 |
| Capture and pick | Registry search and existence checks | E reports, P reads | cached report | F1 |
| Act | Teleport to a value | P to E | one shot | C6 |
| Act | Fire an entry or trigger for a player | P to E | one shot | D2 |
| Act | Give an item from a field | P to E | one shot | D2 |
| Act | Edit a protagonist's stored data | P to R, E sees it | one shot | out (panel to realm) |
| Preview and play | Preview a step or scene (`Simulating`) | P to E | long running | A3 |
| Preview and play | Scrub a scene: cursor, play, pause, speed | both | long running | A1 |
| Preview and play | Timeline playhead follows playback in game | E to P | stream | A1 |
| Preview and play | Hot reload while standing in content | P to R to E | continuous | out (panel to realm) |
| Record | Record movement into a segment, record over frames | P to E to R | long running, one batched commit | A1 |
| In game tools | Road network editor, region shape editors with undo and redo, region workspace | in game, E to R | long running, many commits | C3 |
| Inspect | Live formula values per protagonist | E to P | stream | B2 |
| Inspect | Stored data view with live changes | E and R to P | stream | B1 |
| Inspect | Online index and online players list | E to R to P | stream | B4 |
| Inspect | Running interactions, holds, chains for a player | E to P | stream | B1 |
| Inspect | Region and pathfinding debuggers | in game | long running | dropped |
| Inspect | Engine reports: registries, worlds, plugin ids, versions | E to R | on connect and change | F1 |
| Testing | Play content on a development realm | P to E | long running | dropped |
| Testing | Presets for test state | P to E | one shot | dropped |
| Testing | Simulate other players or groups | P to E | long running | dropped |
| Panel engine | Tutorials that react to what the user configured | panel engine | long running | H1 |
| Presence | Who edits which page and field; cursors | P to P | stream | out (panel to panel) |
| Presence | In game spectators see others' edit previews | E to players | stream | C4 |
| Other | Account linking, several accounts, fast switching | P and E | setup | D4 |
| Other | Publication status and errors pushed to the panel | R to P | stream | out (panel to realm) |
| Other | MCP or AI assistant writes content | service to R | one shot | H2 |

## Draft

### Two-way editing

**Decided, and mostly built.** Points 1, 2, 4, 6 to 12, 14 and 15 are in V1 as far as [the next section](#views-following-and-acting) describes them. Points 5 and 13, and what points 3 and 14 say about tools and recording, wait for [overrides](overrides.md) (15) and scenes (18). The numbered decisions retain the references used by the other records. The scenario inventory above gives the product goals.

1. **Endpoints.** A tab already has a session in the panel engine. An active editor adds a fresh registration for the lifetime of its mounted view. Several panes can coexist. Only a view following the relevant tool can receive its focus actions. On reload restore authorized selections and current state. Never reuse a retired registration.
2. **Targeting.** A user preference, a Minecraft player session and the pane controlling an activity can be different. Resolve the intended destination once at the click. Use [routing](live-data.md#routing) for addressed actions and deliberate fan out. Keep the result with the initiating view.
3. **Shared state.** Both environments read and change the same authorized facts. A headless game tool belongs to its player activity. Leaving an observing view removes its demand. A selected point, raised hand and playback position must be discoverable without a preceding message.
4. **Results.** A single action reports `Done`, `Denied(reason)`, `NotHandled`, `Failed(reason)` or `Unknown`. Show the actual recipient and any partial result. A repeated click while pending joins the same request. An explicit new action after uncertainty warns that the previous effect may have happened. Long operations return an accepted operation identity and expose progress separately.
5. **Activities.** Use the [Hold clash rules](interactions.md#clashes), a fresh use id, local buffers and typed state. A late stop cannot end a newer use. In game escape works without a tab. [Scene rehearsal](scenes.md#shared-rehearsal-and-recording) is shared by scene across all participants, with one recording roster and playhead.
6. **Capture.** Copy a value already shown through a normal guarded edit. Sample game state on the engine when current or coherent inputs are required. The engine can save without a tab. A durable field location remains fixed if focus changes mid gesture. See [capture](capture.md).
7. **Freshness.** Run published content against a named publication. Offer publish now for a newer draft, surface blockers and show progress on relevant engines. Wait for the intended execution targets. Check the publication again on execution. An unrelated engine does not block the click. Draft tools read saved content directly. A preview uses a validated snapshot and suppresses real gameplay effects.
8. **Presentations.** Extend the existing catalog with typed watch expressions, exposed actions and accepted view events. Use the existing navigation and notification instructions. A Minecraft pick may focus the following inspector. A passive tab stays where it is. An unclaimed request that should survive a closed tab is stored and shown when an authorized reader arrives. Never replay a stale navigation.
9. **Target choice.** Store `ChosenTarget(user, target)` as a preference. Present a watch of Minecraft `OnlinePlayer` records with the session, which names the player, and the name they show. Preserve individual connections when there are several. A user can pair their own character with a tool while another creator works with a different player. Neither choosing nor following a player asks anything of them. A preference confers no control rights.
10. **Engine reports.** Read the current `ContentReport` from the producer row of each engine, including the applied publication or failure. Show “applied on N of M” using the intended topology and connected engines. Loading is distinct from an empty set. Replace the test bridge's file when the real report can prove readiness. Engine kind remains the topology artifact id. Registry knowledge survives outages in the stored [report of each server](node-10.md#server-knowledge). The Paper server trait belongs to the engine identity.
11. **Authorization.** Generated routes bind the user or service. The server verifies each tab, exposed operation, payload, resource, player permission and realm mode at execution. Server tools require permission in game. Editing and rehearsal run on development realms. Inspection is read only and separately authorized. Team roles and account links may refine these checks later. Reject forged platform events even from a member. Revoke active views and controls when permission ends.
12. **History.** Use [guarded draft writes](authoring-writes.md#editing-a-saved-draft). Name the acting service or user and the verified initiator. One accepted gesture or take is one undo unit across clients. Preserve independently changed paths. List edits use the existing item existence guard.
13. **Visuals.** Derive controls and highlights from live state. Preview geometry is temporary and keyed by gesture and creator. A release presents the saved result without snapping back to published content.
14. **Demand.** [Remote observation](live-data.md#demand-across-engines) serves panels, formulas and engine rules. Distinguish an observed transition from the start or end of tracking. Multiple readers share one producer. A world action and every recorded frame must survive coalescing of display updates by taking a different path.
15. **Watch lifecycle.** A tab requests a permitted type, projection and bound keys through `WatchView`. A view can cancel one watch without disturbing another. The panel engine shares reads, checks wire representability and scopes every push to the intended user, session and registration. The browser has no bucket credentials. Start with a snapshot, epoch and sequence. Batch by bytes with a completion marker. Keep changes during installation. A gap, missed heartbeat, new epoch or reconnect invalidates the old stream and starts a fresh snapshot. Ignore retired pushes. Recover X-ray detail separately by cursor and disclose missing evidence.

### Views, following and acting

The panel uses `WatchView` for current values and picks, and `EmitEvent` for an action it asks an engine to run. Both use the tab's presence session.

- **View.** Each mounted pane opens a view under its tab session with a fresh id and renews it within 30 seconds. The panel engine rejects duplicate open ids and keeps a bounded set of recently retired ids. Every push names the tab, the view and a sequence. Renewal returns the last sequence the engine published. This reveals a missing final push even if nothing else happens. The tab ignores retired views, opens a new view after a gap or a gateway change, and stops on an explicit denial.
- **Exposure.** The SDK parts `ExposedEvent`, `ExposedLive` and `ExposedPick` name what users may cause, read and receive. A request for a type without such a part is refused. `ExposedLive` also gets the keys that a request names, so a part can limit a user to values of their own. The panel engine asks the part again at each renewal and before each pick. The running engine asks `ExposedEvent` once more before it handles the event.
- **Following.** A panel user is an admin of the server, so a player is never asked, cannot refuse and is told nothing. A follow starts when a pane asks for it and names one connection of the player. The user must be allowed the pick by its `ExposedPick`, which is asked when the view opens, at each renewal and before each pick. When no server that can be reached holds the connection, or that server has no source of the pick, the follow ends and the pane says which of the two it is. A pick counts only when the server that holds the connection vouches for it. One view of a tab follows at a time, and a second one takes the follow over.
- **Reload and loss.** A follow belongs to one view and is not remembered for the next. After a network gap the same pane opens a new view and asks to follow again. Replacing the pane ends its follow, and the new one hears only later picks. While the player is between two servers the follow waits, and it goes on when the next server has a source of the pick. It ends when the player leaves, which shows once their session is no longer kept for a takeover, or when they connect to the same server again, even though Minecraft reuses the same session id.
- **Remembered target.** `ChooseTarget` stores `ChosenTarget(user, target)` in the realm, and a tab reads it back as the live `RememberedTarget` of its own user. A new tab starts with that player. After that only the tab changes its choice, so another tab never moves a target under the user's pointer. The choice names a player and no connection: the one online connection stands in, and with several the user picks one. A player who reconnects is chosen again, and a pane that followed them must ask to follow the new connection. Engines store values only once their realm published something, so before that a choice lives in its tab alone.
- **Acting.** A presentation declares `emit(...)` with a generated builder. The tab freezes the arguments and selected connection on click. For an event about that player, only that connection is eligible. A different subject uses the ordinary single destination rule. A retry joins the same occurrence at the same gateway. If a gateway restarts after the click might have reached it, the tab reports an unknown outcome. It never repeats that click on the new gateway. Feedback includes every destination, including partial success.
- **Availability.** While a control that acts is shown, the tab asks `EmitEvent` with `check` whether its event would be sent and run now, and disables the control with the reason until the answer is yes. The panel engine and the engine that holds the player check the same tab, exposure, permission, connection and rules as for a click, and run nothing. A publication counts only when the action names one. The tab asks again every 5 seconds and when its connection changes, with at most 4 questions out at once, because `ExposedEvent.permits` does not tell when its answer changes. The answer is for showing only, and a click passes every check again.
- **Watching a value.** `watch(HealthKey(protagonist = target)) { ... }` shows the newest value of one key, and Kotlin requires every key with its type. `watch(HealthAll()) { ... }` shows all values, or those of the keys it is given. The presentation must say what is present and what an absent value looks like. Loading and unavailable have a plain default. A missing target counts as unavailable with a reason, never as absent.
- **Reacting to a pick.** `picks { on(NodePickedDefinition) { pick -> navigate(pick.resource) } }` lets the user follow from the mounted pane. A reaction can only navigate, focus, select or notify. The wire has no case for anything else, so a pick can never edit or send an event. Closing the pane ends both the views and the reactions.
- **Copying a shown value.** `input.capture(value)` is a guarded edit of the field, with the value and saved baseline read at the click. It needs no wire type of its own. To sample a value on the server, a button sends an event with the field as a `BoundPath`, such as `UsePosition(player, into)`. The engine that holds the player gives the value, and it is saved as a guarded edit of that user ([node-10.md](node-10.md#editing-the-field-from-the-server)).

### Existing seams

The client already has organization presence and a tab session. The gateway can use the generated realm actor scope. `EditorAction` in `skir-src/editor/v1/action.skir` has local, realm, navigation, authoring, create and emit cases. `PanelInstruction` in `capability.skir` has invalidation, opening a resource and notifications. Extend these declarations with typed bindings. The panel engine can relay catalog data without assuming an extension has installed executable code there.

### Proof still required

Use distinct users and two panes of one user, then close, reload and revoke one. Prove a wrong tab cannot move a player or receive another user's data. Confirm a delayed pick cannot navigate a replacement pane. Exercise the same tool with no panel, from a phone, and with keyboard only. Run the cross client and interruption cases in the [plan](live-gameplay-and-editing.md#implementation-and-first-failing-tests).

# Live gameplay and editing

**Approved for implementation, 22 December 2026.** This is the implementation plan for 8, 9a, 9b and 9p, with integration work for 15, 16, 18, 19 and 25. Start on current `features/v1`. PR #582 is closed. Keep its failure cases and GAME-D1 as requirements. Its old event runtime, session copy, generator and delivery loop stay on its branch.

## The experience to preserve

A creator selects a camera point in Minecraft. Its inspector opens in the pane following that tool. Another creator changes the easing in the panel. Both see the new path before publishing. They arm camera and actor tracks from different Minecraft sessions. Both screens show the same countdown, position and recording status. One accepted take is one undoable edit. Ordinary players continue to experience the published scene.

The same features must work separately. A player can draw a road with no tab open. An author can inspect a live quest without taking control. Gameplay can maintain a health condition with neither an editor nor a debugger. A third party can build a rehearsal desk with the same extension API.

## Design boundary

| Need | Owner and lifetime | Consumer |
| --- | --- | --- |
| Health, current server, handle preview | The producer supplies a `Live` value while demanded. A preview also ends with its gesture. | Observe the latest answer. A slow reader can miss intermediate answers. |
| A performer's raised hand, target preference, rehearsal clock | A realm transaction changes a `Stored` fact with the appropriate identity and lifetime. | Watch it even after reconnect. End or expire temporary facts explicitly. |
| Select, highlight, open, pause | A typed event addressed to an identity or an open view. | One occurrence per intended destination. A reply describes that attempt. |
| Move a point, accept a take, undo | The realm admits a prepared edit against the saved draft. | Every editor reads the resulting version. Publishing remains separate. |
| Camera, controls, highlights | A rule derives a Hold for as long as it applies. Local mutable objects and sample buffers belong to its Runtime. | Restore control when the activity ends. |
| Why a link failed | The running engine records evidence of its actual decision. | Read retained occurrences in order and watch for more. |

Values, events and edits are the public operations. A clock, a tool and an inspector are uses of these operations. There is no general room, editor mode stack, client message bus or second formula graph. The records below specify the implementation details.

## Extension contract

Use ordinary catalog records. The following Kotlin is the proposed call site, including generated names. Compile these examples as fixtures before committing to the spelling. Existing `@Rule`, `Values`, generated accessors, `Event`, `emit`, `EditorAction` and `PreparedEdit` retain their jobs.

```kotlin
data class Health(@Key val player: Protagonist, val value: Double) : Live

@Rule
fun Tick<EveryTick>.health(player: PaperPlayerState) =
    Health(player.protagonist, player.health)

// In a presentation, target is a checked expression for a protagonist.
watch(HealthKey(player = target)) {
    present { health -> text(health.value.orElse(literal(0.0)).formatNumber(fractionDigits = 1, locale = "en")) }
    absent { text(literal("No health yet")) }
}
button(HeaderItemId("highlight")) {
    action(emit(HighlightRegionAction(player = target, region = currentRegion)))
}
```

Generate a typed key from the record’s declared keys and a typed action from the event’s catalog fields. Use named constructor arguments so Kotlin requires every field. Keep these descriptors beside their types so authors need no handwritten companion. A watch produces a typed presentation input with loading, present, absent and unavailable states. The present branch exposes the ordinary typed value expression. A collection read explicitly uses `all` and can bind a subset of keys. Require every key for a single read. Reject a missing key, a wrong field type, a local trait on the wire and an ambiguous event subject at build time. Give multi-identity events an explicit `@EventSubject`. A target expression can be missing. Resolve it in the enabled branch and freeze the evaluated arguments on click.

Expose `EditorContext.session` and the selected target as host inputs. The panel renders catalog data. It requires no extension Dart code. The generator emits descriptors for allowed calls, watched projections and accepted replies. Validate at both ends against the deployed catalog and current authorization. An action declaration grants no permission by itself.

```kotlin
// A tool's saved input follows a resource in the draft, even when it has no publication.
@Rule
fun EditingRoad.handles(road: Saved<RoadNetwork>): List<HandleHold> =
    road.value.nodes.map { node -> HandleHold(session, node) }

// The view declares what an incoming pick can do.
picks { on(NodePickedDefinition) { pick -> navigate(pick.resource) } }
```

Here `EditingRoad` identifies the road and active tool use. The generated plan must bind exactly one resource key for `Saved`. The latter is a scoped read of authored data, including its edit baseline. Bind this read only in editor activities. Preview state may overlay it. The game keeps reading its own applied content. A mounted view registers the second declaration and its expected type. Use existing presentation actions and `PanelInstruction` where they fit. Limit incoming actions to declared, authorized navigation, focus, selection and notifications. Mutating actions require an explicit local action. Two distinct picks can attract attention twice even when the selection is equal. A retry of one pick handles it once.

### Proof with an unrelated extension

A performer raises a hand in Minecraft. A session scoped stored request names the show, performer and current cue. Two directors answer from different tabs. A guarded claim accepts one desk. A late opener sees the outstanding request. GO names the expected and next cue, so replay cannot advance twice. A disconnected desk releases control, and the performer can leave immediately. The show view watches requests, the player sees a derived display and a pick can focus that desk. Exercise this through generated declarations with no feature names in the transport, panel dispatcher or graph.

## Who can act where

1. Keep the existing distinction between user, Minecraft principal, session and engine. A target preference can follow the user across devices. A control relationship belongs to a particular player session and authorized surface. Neither implies an account link.
2. An open tool registers a fresh view id under the tab session. The user explicitly follows or accepts a tool. Following what a player selects starts at once: the player is neither asked nor told, since it only reads. For control either end can invite. With no link use a short lived, single use invitation scoped to the realm and approved by the other end. A creator may observe multiple authorized players. Every acting control shows its player, track and tool. A performer can revoke or leave in game.
3. Bind the caller at the gateway and check realm, membership, capability, allowed operation, subject and resource scope. Paper checks its player permission. The panel engine verifies the tab. A view id selects a recipient, never proves authority. Recheck on reconnect, changes of scope and execution. Keep the verified actor distinct from the initiating player and the target. An arbitrary tab cannot forge a join, a cue or an edit on behalf of another user.
4. Closing a pane retires its registration. An old focus event cannot navigate a replacement pane. Closing a tab removes its previews and releases controls it owns. A game tool started independently can continue. Another client may join by authorization and reconstruct state. No side effect is replayed on reconnect.
5. Where two activities require the same controls, use [Hold clashes](interactions.md#clashes). Refuse with a reason or explicitly replace the conflicting activity as a whole. A sidebar can coexist with a camera. Stop and release name the exact activation, including when a tool is reopened. Local escape and restoring controls must work even when the realm is unreachable.

## Execution contracts

- [Live inputs and remote demand](live-data.md#demand-across-engines) cover readers on any engine. Compute gameplay transitions at their owner. Changing the reader set is tracking, never a game transition.
- [Delivery](live-data.md#routing) distinguishes a specific player action, fan out to a fixed set and source observations. A local verdict never waits on the network. A durable obligation belongs to a realm transaction.
- [Panel access](panel-engine-communication.md#two-way-editing) covers watches, actions, attribution, feedback and reconnects. A request to run published content names the requested publication. The executing engine checks the version it will actually use. Editing works when publication is blocked.
- [Draft reads and edits](authoring-writes.md#editing-a-saved-draft) cover temporary previews, stable item ids, conflict detection and history. Capture freezes the sampled value once.
- [Shared rehearsal](scenes.md#shared-rehearsal-and-recording) defines one playhead per scene, arming, countdown, independent track capture against that playhead, review and recovery. Public playback stays separate.

## X-ray

The game graph answers what is true now. To explain a past decision, record evidence as the runtime makes it. Instrument source receipt, verdict merge, parameter resolution, entry applicability, parked start merging, handler start and finish, links, commit decisions, delivery and Hold clashes. Reuse the occurrence id, attach parent ids, engine activation, sequence, player, entry and publication. Preserve multiple parents on a merged start. A result can say that the runtime skipped an entry for a missing parameter. It cannot infer a reason inside an arbitrary extension function.

Keep compact counts and last observed reasons per player, entry and outcome under a bounded budget. For authorized inspection, retain an ordered window of detailed records with per player and engine caps. Watch the newest cursor and page the detail. On eviction or restart mark the gap. A move joins segments by cause, without claiming a global clock order. A historical answer is only as precise as retained evidence. Report unknown when no occurrence was observed.

Opening the trace must cause no extra game reads, subscriptions to gameplay sources or formula evaluations. Live formula inspection is an explicit value watch. Read only data the user may see. Suppress private payloads by default. Detailed recording requires permission, ends on expiry or revocation and sheds detail before delaying gameplay. Test both a noisy tick source and a rare refusal. Expose which entries ran, were denied, skipped, merged or failed and which reason was observed. No extension instrumentation required for framework decisions.

`EngineEvidence` keeps the records of one engine run in memory. Counts run even without a viewer. They combine equal outcomes across destinations. Each detailed answer names its destination. Each engine accepts up to 32 simultaneous inspections, at most four per user across tabs. Viewers of the same player share a window of 512 records. When it fills, the oldest record of its most frequent kind goes first, so a rule that runs every tick cannot push out one refusal.

A gameplay writer tries the store once. If it is busy the writer skips the sample, including its count. During inspection the missing record takes a sequence number in that player's window. A page reports the number of skipped or evicted records since the cursor. A new window reports a restart with an unknown gap. Counts describe what was observed and cannot establish that something never happened.

The sender and every recipient identify an occurrence by the service proven by the broker, the sending engine run and an id within that run. For a panel action the source is the realm host. The host gives the accepted action its own id. Retrying the same click joins that send and the browser's click id stays out of the trace.

Each page names the recording engine run. Queued work names the publication at enqueue time and execution names the publication actually used. A rule records its start after resolving inputs, then its finish, failure or timeout. Denials keep their outcome and omit extension supplied codes and text, since either can contain player input. The gateway and inbox accept nonblank identifiers of at most 128 characters for delivery ids, sender runs and requested publications.

A tab reads through the panel engine (`ReadEvidence`), which verifies the user and the tab. The engine that has the evidence serves only the service that owns the realm (`ReadEngineEvidence`), checks that the panel engine holds the tab and asks its own `InspectionAccess` parts on every read. Without such a part nobody may read. A pane can name an engine and lane in `WatchView` before its first read. The panel engine uses the verified tab to resolve the current grant and watches `EvidenceAdvanced` through the live graph. The pane receives only a watch id and the latest record number, or an empty answer when it has no current value. The inspection key stays inside the engines. A pane renewal keeps the view open. Only an authorized read extends the inspection. A missed update clears the pane’s cursors until a fresh view supplies them.

A permitted read starts or renews an inspection for 30 seconds. The panel groups pending reads and watches under a private grant for the tab and lane. It checks access again when a page returns. A refusal retires the grant and asks each recording engine to close its inspection by id. A delayed response cannot restore that grant, even if the viewer regains access. A fresh grant gets a new inspection id so a delayed close cannot end it. If the engine is unreachable the lease expires on its own. Recording ends and the window is discarded when the last inspection closes or expires.

### What the panel shows

The panel shows two lights. Their source decides which one, so no entry declares a kind.

| Light | Means | Source |
| --- | --- | --- |
| Lit, without movement | True for the player now | A live value of the entry and the player: `InAudience`, `Running`, `ScenePlaying` |
| Outline with its age, after one flash | Happened at a moment | Evidence records |
| Light along a line, once | The step at one end caused the step at the other | `causes` of a record |

A record without an end never counts as true now, because a finish can be missing from the window.

A trigger is an entry with the event that came to it, so entering and leaving one audience are two triggers. The panel keeps the last path per player and trigger for as long as the tab is open, because the engine discards its window. A path stays until its trigger runs again for that player or a person clears it. Clearing leaves what is true now, and what the same run does afterwards still shows.

The panel works on example data. It still needs:

- An `InspectionAccess` part that lets somebody read evidence.
- One watch for the live values of the entries on a page for one player, with `since`, the expected end of a wait such as `DelayDue.at`, and the value of the condition that keeps an audience out. `AudienceMember.since` stands beside `InAudience`, and no reason is kept for a false criterion.
- The end of a step, joined to the occurrence that started it. `Running` has a `Step` and evidence has an `OccurrenceId`, and nothing links the two.
- The entry and event at the root of a chain on each record. Without it a path whose first records were evicted has no trigger.
- What an entry came to in words, such as the message that was read, and what its formulas gave. Evidence holds neither on purpose, so this needs a separate watch with its own permission.
- The time on the engine beside each page. Ages compare `at` with the clock of the browser.

## Where the implementation belongs

| Owner | Extend | Check before handing off |
| --- | --- | --- |
| Engine and SDK | `EngineGraph`, `ServedKeys`, `EventRuntime`, `Chains`, `Presence` and generated rule plans | A cold follow differs from no holder. Local verdicts never wait. An observer cannot change outcome. |
| Contracts and transport | `skir-src`, `services/protocol/transport-routes.yaml`, generated bindings and backend permission fixtures | A member can invoke only exposed actions. No raw session or player payload proves identity. |
| Realm and saved data | `RealmAuthoringOwner`, `SurrealAuthoringStorage`, `EditExpectations` and the shared `authoring` module | The admission transaction owns attribution and guarded history. One committed response updates every consumer. |
| Panel and panel engine | `PresenceSessions`, `PresentationActions`, `HostContextInput`, `EditorAction`, client dispatch and authoring model | A reconnect renews watches without replaying an action. A retired pane cannot receive a pick. |
| Gameplay extensions | Ordinary rule and presentation declarations, Hold lifetimes, scene tracks and local buffers | First ship a text field and a health value. Feature specifics never leak into grants or the core dispatcher. |

## Implementation and first failing tests

The labels below name deliverables. Keep the existing build graph node ids for downstream work. Each row starts with the named failing proof. Ship a vertical change with its consumers and contract tests in a draft PR. Never stack on a proposed interface whose implementation has yet to land on the parent branch.

| Slice | Start when | Deliver | First failing proof |
| --- | --- | --- | --- |
| A · local values, 8 | Current v1 | Generated live writers, first read, demand, equality, lifecycle, tracked formulas and audiences on the existing graph | LIVE-1 health crossing a threshold changes audience membership once. Quit and opening inspection change no counters. Use real Paper for the visible result. |
| B · destinations, 9a | Current v1 | Session claim generation, typed engine inbox, one action and fixed fan out, ordering, retries and results | DELIVER-1 on two real NATS engines, A executes, the reply is lost, the holder restarts. The action stays single and the caller sees unknown. Also move after success with no loss. |
| C · saved editing, 9b | Current v1 | Caller attribution, scoped saved reads, engine access, commit receipts, history and guarded undo | EDIT-1 real realm, a concurrent edit wins over a delayed capture. Resend of a successful save creates one history item. |
| D · remote observation, 8 and 9b | A, with B for occurrences | Producer discovery, shared demand, release, mirror transfer, remote source activation and publication reports | WATCH-1 two readers and no local consumer open one producer. One reader leaves, a move occurs, the other still updates. Last reader closes it. Prove a remote event separately. |
| E · the two clients, 9a, 9b and 9p | B and D, C for capture, panel prerequisites for UI | Generated actions and watches, target picker, pane registration, guarded reverse actions, availability and results | GAME-D1 a tab runs a message on the selected player, the player sees the requested text and the tab gets its result. A game pick opens only the following pane. |
| F · tools and inspection, 15, 16, 19 and 25 | A to E, with actual Holds for controls | Activity lifetimes, handle preview, road edit, cursor history and Cue Desk conformance example | TOOL-1 delayed release cannot end a newer tool. WHY-1 two identical starts merge and explain both causes without changing gameplay. |
| G · scene integration, 18 and 25 | C to F and scene tracks | Shared editing clock, roles, arming, capture, review, undo and playback isolation | TAKE-1 two creators on separate panels and players arm distinct tracks. One shared start records aligned samples. A third viewer joins. A stale seek and old stop have no effect. |

A, B and C can be prototyped independently. Name one owner for shared Skir declarations, generator fixtures and the engine composition point. Land shared changes once. D and E can build against the merged seams. X-ray evidence can start alongside B. Clock based formulas integrate 7, inherited field undo integrates 12, and actual position capture uses 10A and 10C. Prove capture first with the player's name in a text field. The plan includes downstream integration without requiring the whole scene engine to start 8 or 9.

### First parallel assignments

Start three implementation branches from the same verified v1 revision. The A owner controls rule generation, the graph and its live inputs. The B owner controls session claims, event dispatch and route generation. The C owner controls authoring admission, history and draft projections. Have one integrator apply shared contract and composition edits, verify that each producer has a real consumer and keep dependent work in draft. A slice that touches a sibling’s boundary first supplies a failing integration test. Do not write parallel versions of the same abstraction.

Check in after the first real two engine and realm proofs. Revisit the model only for a demonstrated break in semantics, an irreversible product choice or a new dependency. Start the panel integration on the real panel base. Keep the two pane test and a headless client independent of unfinished UI work. Approval starts this work. Merging remains a separate decision.

### Acceptance and handoff

- Compile positive and negative SDK examples and generated Kotlin, Rust and Dart consumers. Exercise generated grants with distinct users, wrong realm, forged origin, stale view, revoked access, unrelated book and an unsupported type. Verify refusal reasons and absence of effects.
- Use deterministic order tests for lifecycle, duplicate calls, saturation, interrupted capture and gaps. Exercise real broker and realm boundaries. Use the panel testkit for two panes, reconnect, keyboard and disabled reasons. Use the panel driver and real game requirements for what the creator and player actually see. Replace the test only publication probe once the real report is proven.
- Demonstrate the [original layer 9 journey](closed-beta-roadmap.md) in two tabs, then in reverse with no tab, plus the shared rehearsal and Cue Desk cases. Compare demand counts, tick cost, reconnect time, observed clock error and retained bytes under load. Require bounded growth and no blocking of the game thread. Document measured limits before enabling recording or inspection by default.
- For each slice run the current repository checks selected by `cargo xtask check --list --base <base>`, always include quality, check leftovers and follow the current review rules. Keep servers under xtask. No schema compatibility paths or generated commits.

### What the experiments establish

A Kotlin experiment using stand-in generated types compiled the named calls and rejected a region as a player, a watch key sent as an action and an omitted region. An alternative lambda builder allowed a missing field. Real KSP output still needs to pass the same fixtures.

Small standalone models caught a repeat after a successful player move, a stale stop, a draft overwritten on retry, two histories with equal counts, and a cancelled countdown whose acknowledgements could start its successor. A fixed roster and a fresh attempt id distinguish the latter. These are counterexamples and proposed semantics. They do not prove scheduler accuracy, generated API ergonomics, broker behavior or deployment performance. Those are release gates in the slices above.

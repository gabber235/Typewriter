# Minecraft values, formulas and server edits

Merged in #684 on 27 December 2026. Covers 10A, 10B, 10C and their 10p experience. This is the contract it was built from, so check the code for exact names. Not built: selective book distribution, picking in the game and wider text preview. API spellings are illustrative. The baseline is `b08687e1b2` on the v1 line. This record takes precedence over earlier layer 10 sketches where they disagree.

## The outcome

A creator stands at a ferry landing, copies their position into a teleport action and makes only the facing direction dynamic. They hold a plugin-made ticket and copy it into a reward. They give it a coloured, personalised name. Redemption checks a ticket marker and an allowed type, so a cosmetic rename is harmless. A failed crossing follows the creator's refusal link. The player sees the intended message and the creator can trace which entry supplied its reason.

The same book can run on two Paper versions. The editor shows what each server actually supports, including when a server is offline. A book that needs different behaviour per version can express it in formulas. Neither a server update nor a plugin reload rewrites the book.

The three parts share typed values, ordinary formulas, reports and authoring paths. Deliver them through independently reviewable changes. A working teleport alone does not complete the work. Book distribution has its own delivery and proof. Dynamic servers are deferred.

## What to reuse and what to change

| Owner before node 10 | Kept | Added by node 10 |
| --- | --- | --- |
| `FormulaModel`, `FormulaSites`, `ExecutionValues` | Explicit root `Var<T,C>`, typed references, context parameters, tracked evaluation | Recognise computed descendants at their actual positions and materialise a plain result |
| `Handler.Context`, chain entries, event evidence | Typed chain data, link firing, local and guarded change semantics | Bind outputs to producers and outgoing links, share reachability with the checker |
| `Stored`, `Engine`, `AuthoringGraph` | Owner lifetime, transactions, incremental reads | Admit engines before players join and feed report revisions to authoring checks |
| `ReadCollection`, presentations | Realm search, stable keys, paging, typed rows | Supply actual value rows without manufacturing resources |
| `ExposedEvent`, `BoundPath`, `PreparedEdit` | Selected connection, origin, stable paths, guarded save, undo log | Transport a typed destination, preserve user authority and return edit outcomes |
| Minecraft capability and Paper runtime | Shared catalog types, engine parts, platform adapters | Implement game values, component coverage and version selection |

No global registry service, game-specific formula interpreter, parallel edit log or capture protocol is needed. Extend existing contracts where a value cannot currently cross a boundary.

## Recursive formulas

An extension opts in once with `Var<Position, InteractionContext>`. Outside a declared root, an ordinary field stays concrete. Under its plain form each value can remain concrete or be replaced in full by a formula returning that position's type in the root context. A computed parent has no editable descendants. A concrete parent can mix captured and computed children. This applies to optional values, concrete implementations of interfaces, record fields, collection elements and both sides of map rows. Structural metadata such as stable item IDs, schema discriminators and ownership edges never become expressions.

For example, keep a captured world and coordinates, compute yaw and replace the whole enchantment list of a reward with a formula. Its lore can still have individual computed lines. Selecting a different implementation or replacing a subtree is an ordinary undoable replacement. A write to a sibling leaves formulas alone. Configuration patches keep their existing precedence and meaning of `inherited`. A formula below a concrete contribution gets its field context, without introducing overlays on computed results.

1. Carry the inherited context in the checked position while descending through `Var.Value.value`. Plain descendants retain their normal shape and stable paths. Admit the existing named computed form specialised to the expected child type only at eligible positions. An explicitly declared inner Var establishes its own checked boundary. Reject mismatched contexts and malformed wrappers on both clients and realm.
2. Share that decision across catalog opening, `ValueAdmission`, `ResourceValueMapper`, formula discovery, reference repair and Dart portable validation. Stop descending at a computed site. Preserve null, unfinished, unset and computed as distinct states. Keep function bodies under their declared signature with access to the enclosing context, including item predicates.
3. At compilation collect dependencies and required inputs for the selected field and its descendants. Preserve mixed subtrees as checked authored data through `VarNativeBinding`. Never manufacture a Kotlin `Position` with a formula in a numeric slot. At a handler read, evaluate needed descendants in one consistent context, assemble the plain record through native bindings and track actual reads. A failing child fails the containing read with its exact path. Detect duplicate computed map keys or set elements before applying effects.
4. In the panel use the existing type editor plus the formula switch at eligible positions. Bind completion and diagnostics to the nested site. A captured or pasted whole value can replace a formula explicitly. Undo restores text, bound references and collection identities. Switching an ancestor to computed invalidates stale child edits.

Prove this with shared Kotlin and Dart admission vectors, a formula inside a reordered row, a function reading the protagonist, a mixed value loaded from a publication, and a plain field outside Var rejecting the same edit. Verify a change to an unrelated sibling does not reevaluate a watched leaf.

## Chain outputs and refusals

The current class-keyed bag in `Handler.kt` replaces two records of one type. Rework it directly. Keep chain-wide data such as occurrence and seed separate from entry outputs and step-local named inputs. Key outputs by producing resource including instance identity, declared output name and type evidence. Bind by name even when two inputs have identical types. Preserve sharing between forks without letting one branch mutate another.

Declare outputs against the entry's outgoing link fields in its checked catalog. Generate Kotlin helpers for typed declarations and validate content-defined declarations through the same dynamic scope rules. Firing a link supplies exactly its declared records. One that can be missing has a type that may be empty (since 2026-12-27). A second visit to the same entry replaces that producer's prior outputs on that path, clearing outputs absent from the new branch. Separate producers never overwrite one another. Keep the existing occurrence, repeat, merge and seed semantics when integrating node 7.

| Where a formula runs | Available information |
| --- | --- |
| Entry condition and action inputs | Its declared context and reachable upstream outputs |
| Changes | Also the successful action outputs already available at this step |
| Success link | Outputs guaranteed on success |
| Refusal link | A refusal message and any guaranteed branch data |
| Join | Available when supplied on all paths. An error on some paths, fixed by an input where they come together (since 2026-12-27, built with node 11 and not merged; V1 reads such a value as nullable) |

Analyse the graph once per affected sequence in the shared formula runtime. Read incoming links and their source fields from draft relations or compiled edges. Start at reachable entry points, including external starts with no prior record. Propagate possible outputs by union and guaranteed outputs by intersection, applying the producing edge's replacement rule. Iterate to stability for loops. Include the first visit and never infer a guarantee from a cycle alone. Recheck when links, root status, output declarations or bindings change. Use the same result for completion, checking and execution.

Support `on_block_break.location`, an unambiguous `location`, and qualified names such as `crossing.refusal.message`. Use the explicit event member to disambiguate a field collision. Preserve the producer reference and output identity on rename. Offer qualification for ambiguity and never silently rebind saved formulas. At a join that only some ways reach refused, add an input ([events-and-handlers.md](events-and-handlers.md#inputs-and-values)). Only capture referenced inputs when passing changes to the realm. Leave audience and book conditions outside chain scope.

**Conditions → action → changes → next.** Conditions stand on the link and on the entry ([events-and-handlers.md](events-and-handlers.md#conditions)), which is built with node 11 and not merged, like the rule for refused links whose conditions are false below. An expected action refusal skips its changes and ordinary links. A synchronous change refusal follows the same refusal links after the action. When the entry stores no refused links, the player gets the message. When it stores some and the conditions of all of them are false, nothing is shown. Unexpected exceptions remain diagnostic failures. An already advanced local change never reopens a chain on a late refusal. Include the source entry, stage and reason in existing evidence. Keep refusal outputs on entries that can use them, following the merged node 7 split into `Refusable`, `Changing` and `Linking`.

For payment first, put a guarded debit on Simple Action before Teleport. Refusal there leaves the player in place. A cancelled teleport can lead to an explicit refund. A debit on Teleport itself occurs after arrival. There is no atomic rollback across Minecraft and stored data. A refund must distinguish an action refusal from a later change refusal if both are possible.

Prove two same-type producers, one output on only one branch of the same producer, a loop taking a different exit, an ambiguous shorthand, a removed link, and a guard reading an earlier event. Exercise direct action refusal, refusal after an effect, no-link fallback and unexpected failure separately.

## Space and gameplay

Keep Minecraft values in `:engine-minecraft` without Paper imports. Supply `Vec3`, integer `BlockVec`, `Rotation`, `Pose`, `Location`, `Position` and `BlockLocation` as in the [spatial inventory](minecraft-types.md#space-world-vector-rotation). Preserve the receiver's extra parts through transforms. A location teleport preserves facing, a position supplies it. Use Minecraft axes and degrees for yaw and pitch, floor negative block coordinates and distinguish block centre from standing on the top face. Reject non-finite results at game boundaries.

| Creator need | Standard library surface |
| --- | --- |
| Place a guide two blocks ahead | Forward, horizontal forward, right, up, relative offsets, look at, facing and local/world conversion |
| Compare points | Add, subtract, scale, lengths, dot, cross, normalize, angle, projection, reflection, nearest, furthest and radius |
| Build a moving camera | Rotate around a pivot or axis, Euler and quaternion conversions, shortest-arc interpolation, lerp and curves |
| Transform an arrangement | Matrix composition, identity, translation, scale, rotation, inversion, points versus directions and round trips |
| Work with blocks and areas | Faces, neighbours, floor, centre, chunk coordinates, boxes, spheres, containment and ray intersections |

Agree on multiplication order and handedness through golden examples against Paper. Return an explicit missing result for a cross-world distance, zero-length direction or singular inverse. Do not silently strip world identity to pick a vector overload. Test `Calls.mostSpecific` with ordinary argument types as well as receiver context, and verify bounded generic inference. Use concrete overloads where they express the same contract more simply. Area math belongs here. Region lifecycle and world editing remain later work.

Follow the existing Health live-value pattern for player position, rotation, hands and target observations. Subscribe only on demand, sample coherently on the game thread, and invalidate on transfer or disconnect. A real occurrence carries its own immutable event fields for filtering. Reading a later mirror must not change which block was broken.

Cover the [layer 10 inventory](events-and-handlers.md#legacy-events-and-actions-by-layer) in full. Add fields to BlockBreak and implement BlockPlace, ConsumeItem, CraftItem, DropItem, PickupItem, Fish, Interact, InteractBlock, ChangeWorld, Teleport, PlayerRespawn and PlayerMove. Include player, relevant hand, block state and position, stack, cause, or from/to as appropriate. Respect cancellation, hand duplication and demand. Verify catalog discovery, conditions, downstream names and the palette for each.

Implement GiveItem, RemoveItem, RemoveItemFromSlot, SetItem, DropItem, Teleport, ApplyVelocity, BurnPlayer, AddPotionEffect, RemovePotionEffect and SwitchServer. Validate before mutating, await the actual result where available and expose useful outcomes such as removed count. Treat request acceptance separately from confirmed arrival for transfers. Check full inventory, insufficient matches across slots, cancelled teleport, absent worlds and disconnects. The initial proposed policy for a requested exact quantity is to refuse before any partial inventory change. Keep gameplay effects on the correct server thread.

## Rich text

Keep authored MiniMessage source intact. Use the existing template editor and formula references throughout, including tag arguments. Parse holes in context and bind typed results as data. A String is literal, `.format()` explicitly parses markup and RichText inserts a component. An embedded value cannot close its surrounding tag, introduce another argument or smuggle formatting through a quote. Validate colour, font, action and other parameter types. MiniMessage quoting alone cannot make arbitrary command arguments safe. Apply the command's own argument constraints and preserve existing authority checks.

Preview with the target's capabilities. When reading game components, merge adjacent identically styled runs, remove redundant styles and prefer exact named colours. Reconstruct gradients only when reparsing yields equivalent output. Compare the full component semantics including inheritance, translation arguments, fonts, clicks and hover contents. Fall back to the faithful unsimplified form or refuse a lossy copy with a field diagnostic. Cover literal player input, explicit formatting, nested interactive tags, dynamic colours and commands, translations and per-version differences.

## Server knowledge

A typed key answers “which value?”. A server report answers “what does it mean here?”. Store only the key in references, locations and formulas. Use one canonical spelling at every input and wire boundary, expanding Minecraft's omitted namespace for comparison and retaining custom namespaces. Keep the domain type in identity so a block and item with the same spelling remain distinct.

Cover every [registry identifier](minecraft-types.md#registry-ids), including the other rows marked R, and the world and component keys. Keep the inventory of other value types for their owning gameplay features. The running server supplies even vanilla choices. Version schemas describe how to read a value, never which keys exist on a particular server.

### From extension to panel

1. An extension defines a key, a typed information record and a reporting rule requiring its platform or plugin. Reuse catalog declarations to associate the key with its report and optional row presentation. A simple domain can supply unit information. For example, Worlds holds a map from World to heights and environment, Items holds stack limits and prototype components, BlockTypes holds allowed property names and values, and a skill plugin can supply parameter descriptions. Use the same typed declaration for a shared picker and generated or explicit formula providers.
2. Persist each report as ordinary `Stored` data keyed by Engine. `StoredProcessor` accepts identity owners. A material does not need to become an identity. Admit the engine from verified topology before its first report, even with no players. Bind the writer to its own realm and engine activation. Reject superseded runs and out-of-order replacements. Update on startup, registry or plugin reload and relevant world changes. Replace a complete domain atomically, removing vanished entries. Retain the last accepted report offline. Retire on topology removal.
3. Measure encoded size, reload latency and changed rows with the largest registries and full nested item defaults. Reuse transport framing. If one record exceeds the proven storage or delivery budget, split immutable details by digest using existing artifact transport and commit the typed index last. Never publish a partial report. Keep full facts available offline and request heavy details only for visible selections.
4. Feed committed report revisions and intended book targets into the authoring graph like coverage updates. Initialise from a consistent read, resynchronise after missed notifications, invalidate dependent checks and revalidate their evidence at publication. No new sync loop per picker. Expose read access through the checked context, enforcing the same permissions in search, suggestions and validation.
5. Extend `ReadCollection` with typed value rows. Reuse the existing DataValue key, add the row payload, support typed exact-key filtering, realm ranking, ranges and stable ordering. Group by canonical key with per-engine facts. Preserve unsaved book and tag edits when resolving targets. Bind the concrete field type at presentation assembly. No fake resource IDs. A custom result can preview an item or offer a sound action. A selected oak stairs block exposes its reported facing, half, shape and waterlogged options.
6. Extend formula member lookup after real members for domain literals such as `minecraft.block.diamond_ore`. Record typed static uses and their source spans. Dynamic constructors remain pure. Fact access such as `world.maxHeight` reads the selected engine's report through a contextual provider. Bind the originating engine for an observed event, expose the local one explicitly and require a choice on ambiguity. Preserve that provenance on referenced outputs. An unscoped pure definition can construct a key but cannot silently select an engine. A missing report yields the existing missing-value outcome. A known absent optional component yields null.

### Example across two servers

A formula reads `event.location.world.maxHeight` after a block break on Dungeons. Survival observes the event. The check binds the output to the producing entry and the read to Dungeons, even if Survival has a world with the same key. Resolving the same key for a local landing on Survival uses Survival’s report. A field that can mean either must expose which engine to use. Stored reports answer the latest known facts. If a rule needs the height at the instant of the break, the event must supply that number.

The editor shows one world row, with the two height ranges alongside the server names. It saves one World key. Picking the world never embeds either range. A later change of height rechecks affected landings and updates hints without modifying a single authored location.

For availability checks, `minecraft.block.creaking_heart.isOnServer` asks the selected server whether the block exists. Use ``engine.gameVersion >= minecraft.version.`1.21.5` `` when a release changes how the server interprets an existing value. Compare the numeric parts of each version. A snapshot with no recognised release leaves the condition unknown. Extensions can use `fitsServer` to check a value against a fact about the server itself, such as whether its release can represent every component on a ticket.

### What the creator sees

| Evidence for the book's intended game engines | Picker and check |
| --- | --- |
| Present everywhere | Enable once, collapse equal facts and show differing facts by named server |
| Missing or incompatible on a known target | Keep visible, disable selection, name affected servers and block publication of incompatible concrete content |
| Never reported | Mark unknown. Do not invent choices. Allow drafting, warn about unverifiable values and distinguish this from confirmed absence |
| Offline after reporting | Show the last report with offline status and continue validating against it |
| Open identifier such as a resource-pack sound | Permit manual entry and warn when the server cannot confirm it |
| No assigned servers | Keep the book editable and explain that there is no target to validate against |

Check constraints as well as existence. A landing at Y 280 can be valid on one server and outside another's range. A shared key alone does not establish compatibility. Validate plain values and unconditional static formula references alike. For explicit version or capability conditions, narrow the targets when provable. Otherwise warn on uncertain dynamic results and check the actual value at use. Never run arbitrary gameplay formulas while publishing. Expose mismatches through diagnostics and evidence, with the player-safe refusal path where applicable.

## Items and versions

Use the existing open record contract mechanism for `Item`. The built-in implementation is `MinecraftItem(type, amount, components)`. A single available implementation opens directly. When extensions contribute alternatives, offer their own presentations and resolve them by their declared type. Prove with an independently authored plugin fixture that builds from an ID and a level, with no change to Give Item. The SDK and saved values have no Bukkit dependencies. Paper belongs in the platform adapter. Fabric implementation is outside this work.

Keep concrete game-stack copying available even with plugin support. An extension may offer a linked definition through its own presentation. Never infer that a creator wants to discard a stack's individual damage, name or plugin tags just because an integration recognises it. Reject ambiguous or lossy conversions. An item predicate inspects the actual stack, including the plugin's typed identifier when available.

### One editable component model

| Choice | Save | Apply on the destination |
| --- | --- | --- |
| Primary copy | Type, count, overrides and explicit removals | Begin from that server's prototype, apply the patch and preserve removals |
| Include vanilla defaults | Type, count and the complete effective component set | Reproduce exactly that set, including suppressing defaults added later |

Both remain editable Minecraft items. Represent this choice on the component set itself, for example inherited with set/remove collections or exact with just the effective set. Reading the platform patch takes precedence over comparing visible values. Do not lose explicit removals. Check uniqueness by component key, disallow simultaneous set and remove, round-trip nested items and preserve distinctions such as custom name versus item name and stored versus active enchantments. Use typed NBT for custom data including numeric widths and arrays. Bound nesting and size, fail visibly on unrepresentable data and leave the destination untouched.

Use typed component keys or generated properties for formula inference. Distinguish reading overrides from reading effective defaults, which requires engine context. Give and display take an Item. Count and remove take a formula predicate over the actual item, with quantity specified separately. Evaluate the predicate against a stable inventory view and recheck before mutation. Test a genuine renamed ticket, a lookalike missing its marker, an explicitly removed default and an unrelated extra component.

### Coverage and translation

- Keep the modern common API. Inventory every release in the supported range from 1.21.4 through the current Paper target (26.3 at this baseline). Compare actual schema alternatives, getters, builders, default removals, transient and persistent behaviour. Maintain explicit inclusive/exclusive availability ranges for types, fields and adapters. Compare game versions numerically, independently of artifact SemVer.
- Start with machine-readable component and entity schemas pinned by revision, verified against real game codecs and Paper. Keep the [generation research](generated-types.md#sources) as evidence. Produce one reviewed description per shape, then emit the repeated declarations and mappings using existing catalog generation. Handwritten adapters own semantic exceptions. Avoid generating an entity editor or a second formula type system. The item surface includes entity and block-entity payloads, container contents, predicates, profiles and custom data.
- Compare generated and handwritten coverage against a reviewed shape inventory. Fail on missing, ambiguous or changed fields, unions and codecs. Exercise all alternatives, including those absent from example stacks. Measure incremental and clean build cost before choosing the generator boundary. Any build-system change needs maintainer approval before implementation.
- Select compatible adapters before loading classes with unavailable symbols. Keep Paper internals isolated by release. Exercise the oldest JVM and current JVM, reload, plugin presence and removal. Reuse existing engine parts and extension plugin eligibility. Extend version eligibility only where necessary. Check assembly on both realm and engine and preserve compatible shared publication identity across hosts.
- Translate automatically only where faithful. For example, test moving enchantment visibility to tooltip display in 1.21.5 in both directions, including combinations that cannot be represented. Never discard an unavailable component while giving an item. Refuse before mutation and identify the exact limitation. When copying a complete value that another target cannot use, preserve the draft and flag the mismatch. Formulas can select alternatives using the engine version or reported support. No version-switching editor. Future upgrade helpers belong with migrations.

## Editing the field from the server

The creator selects a connected player and clicks the position action. Paper samples that connection and updates the saved draft even when publication is blocked. Other editors see the change. Undo restores the previous value, including any formula. Following an existing resource pick still just opens the selected resource.

1. Reuse presentation actions. An already displayed value uses its displayed bytes. A fresh sample emits an ordinary exposed event to the selected connection. Add a reusable primary button with adjacent secondary actions shown on hover or focus, with keyboard and touch access and no compulsory dialog. Position, targeted block, block centre, held item, offhand and include-defaults are actions configured by presentations.
2. Resolve pending edits affecting the destination before sending. Freeze the intended field, selected session and saved expectations together. If the tab changes selection while saving, abort or complete against the original selection, never redirect. Preserve unrelated local edits. Target the actual configuration contribution when editing an override.
3. `TypedPath.bind` already yields `BoundPath<T>` with `ValueLocation` and expected `TypeUse`. Existing paths include stable row IDs and map sides. Add a checked portable representation for this destination in an ordinary typed event and a presentation expression to supply the binding. Carry the original catalog and relevant saved guards. Validate the type parameter and path at both ends, including active concrete form and Var context. A path is an address and grants no permission.
4. Use the gateway's verified origin, operation permission, current connection, edit rights and idempotent request identity. Scope the authorised write to that field. Sample on the target thread, convert to a plain typed value and submit through `RealmAuthoring` and existing prepared edits. The realm independently checks the original facts and current permissions. A fresh read cannot replace the original baseline. Reordering the same row is safe when guards still match. Deletion, retyping, competing edits, quit or missing target must never write elsewhere.
5. Preserve the verified user's authority on the commit through the trusted gateway and realm. `RealmAuthoringOwner` checks both principal and initiator for undo. A service merely claiming `initiatedBy` is insufficient. Bind a delegated write to user, action, field and submission, validate at commit and keep the service in audit evidence. Preserve ordinary undo checks and prove that another user or service cannot undo or redirect it.
6. Return committed identity, conflict, unavailable sample, denial or uncertain outcome through the action response. Extend the current coarse event result where necessary. Retry the same submission without sampling twice. On unknown admission reconcile saved state before another attempt. The panel reports which field changed and offers undo. Never commit preview changes directly to a publication.

A future tool can keep the destination across a hold until the player clicks a block. It must recheck authority and guards when it writes. Taking over input and interactive picking belong to 16 and 25, on the layers of [15](overrides.md). Immediate actions need neither. There is no capture event family, capture mode enum or execution of arbitrary formulas sent by a tab.

## Delivery and evidence

Keep changes to a contract and its consumers together. Combine or separate PRs according to review size and integration risk.

### Review after each major change

Treat each completed capability in the table below as a review point. Alternate between Codex and Neon across reviews. When several capabilities land together, review their combined behaviour in one session. Ask the reviewer to trace a real use through the changed code, check failure cases and look for missing or duplicated proof. Record the reviewer, findings and resolutions with the change.

Use the PR's single `code-health-review` for its completion review. When a PR spans multiple milestones, focus interim reviews on the newly completed behaviour. Only demonstrated harm blocks. Put other findings on the PR's Later list. Recheck only the initial blockers and involve the maintainer before a third round.

### Choose the lowest test layer

Write the failing test first. Prove each behaviour once. Start with a unit test when real inputs and outputs suffice. If the test would need mocks to imitate collaborators, move up to an integration test using the real collaborators. Use end to end only for a remaining observation that integration cannot make. A creator journey describes what must work together. It does not require repeating every assertion in a full stack run.

### Completion boundaries

| Work | Can start from | Behaviour to deliver |
| --- | --- | --- |
| Recursive values | Formula and authoring contracts | Compute one coordinate, then cover nested sites, shared vectors, native evaluation, configuration and undo |
| Producer outputs | Sequence links and formula scope | Distinguish two same-type producers and a split that rejoins. Finish with guarded changes, refusal and completion in the panel |
| 10A values | Existing Minecraft capability, formulas and live reads | Move a player, compute an offset, copy facing and render a formatted name. Finish spatial library, text, key inventory and event fields |
| 10C reports | Stored owners, collections and a first typed key | Server with no players populates a world picker. Finish per-target validation, offline reads, typed facts, extension example and reload |
| 10C edits | Player control, guarded authoring and a plain field | Set a player name remotely, then undo as that user. Finish nested actions, retries and denied writes before adding game-specific presentations |
| 10B items | Key and text contracts plus common value admission | Round-trip a renamed stack with removed defaults and plugin data. Finish all schemas, version boundaries, plugin form and predicate operations |
| Gameplay integration | Relevant 10A or 10B values and chain outputs | Expose a block event's location, follow success and refusal links, then cover the entire event and action inventory |
| 10p | Presentation contracts and the corresponding data providers | Author the ferry from the panel, including mixed formulas, disabled reasons, alternative actions, preview, conflict and undo |
| Selective distribution | Existing topology, tags and publication | Verify actual delivery and target changes, then repeat availability checks against the selected subset |

The graph tracks entry points into this work. 10A owns gameplay independent of items. 10B completes events and actions requiring stack conversion, so 10A can finish before inventory events exist. World reports and position actions can finish without item generation. Item capture needs item conversion. The full creator journey uses the formula editor, the trigger palette and the player controls, which are all in V1. Backend fixtures alone do not close it.

**Node 7.** The stack landed through #677 before node 10 began. Build on its sequence interfaces, seed handling, variable inputs and formula readers. Prove same-type previous/current inputs and seeded repeat behaviour survive the context rewrite. Node 7 supplies no portable typed field destination. Server edits can use the existing saved-edit machinery independently of clocks, choices and schedules.

### Acceptance across the parts

Use the ferry journey to allocate evidence across the [testing harnesses](../../.agents/skills/typewriter-testing/SKILL.md). Each row owns a different observation.

| Layer | What it proves |
| --- | --- |
| Unit and property tests | Coordinate transforms, tag matching, availability across two reports, branch nullability, safe text insertion, exact versus inherited defaults and inventory selection. Use fixed seeds for generated inputs. |
| Realm and engine integration | Use real publication and storage fixtures for empty-server reporting, offline retention, reload invalidation, a typo blocking publication, authenticated undo, stale edits, retry after a lost reply and refusal routing. Assert the exact reason and unchanged state at the affected boundary. |
| Platform integration | Round-trip typed components and custom data through actual Paper codecs at each changed release boundary. Exercise plugin selection, version fallback and a missing schema alternative. Measure report, compilation and frequent event costs here or in the owning scale suite. |
| Panel widget tests | Use `pumpPanel` for computed yaw, disabled choices with server names, secondary actions, unsaved edits and conflict presentation. |
| End to end | Use the Panel driver for a real selected session writing back to the originating field across the gateway. Use a game requirement only for player observations such as the visible personalised ticket or the landing after travel. Keep permission matrices and arithmetic in the lower layers. |

The combined demonstration uses two supported Paper releases. Copy a landing, compute yaw, break ore, issue a ticket and redeem it after a rename. Reject a counterfeit and show an explicit refund on a cancelled paid crossing. Change one server's world report and show how the editor responds. Reuse the evidence above for each claim.

For each implementation change run the affected `cargo xtask check` areas plus quality. Supply game and panel evidence through repository harnesses. Record supported versions actually exercised, unverified combinations and the cost of the new paths. No new compatibility layer for the superseded prototype.

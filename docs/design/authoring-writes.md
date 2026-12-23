# Authoring writes from any client

> **Decided** for the actor, tiers A and B and saved drafts. The open questions at the end remain. Names marked *(proposed)* do not exist yet. Where a later sketch differs from [what is built](#what-is-built), that section is right.

How any client writes authored state (entries, fields, resources, list items, records of any catalog type) to the realm through the one existing edit contract, `CommitPreparedEdit`. Related: [engines.md](engines.md#engine-communication) (engines write authored state directly), [stored-data.md](stored-data.md#transactions) (the optimistic transaction pattern this mirrors), [live-data.md](live-data.md#session) (sessions).

## Editing a saved draft

Approved for [live editing](live-gameplay-and-editing.md). Keep the existing admission path. The numbered rules are the design; [what is built](#what-is-built) says how far it goes today.

1. An editor activity observes the smallest authorized draft scope it needs. `Saved<T>` binds the stable resource id, catalog, saved value and original facts. Load it even if the resource has never been published. Treat `AuthoringChanged` as an invalidation hint. The shared authoring client subscribes before taking the snapshot, remembers hints during installation and rereads on hints or reconnect. While demand remains, refresh the scoped snapshot on a bounded interval even when silent. Expire freshness if the refresh fails. Coalesce concurrent refreshes and discard obsolete replies. Drop the last hint during installation and again while idle. Both tests must converge with no catalog change, further edit or reconnect. Close with the activity. Ordinary gameplay reads the published graph only.
2. On grab, freeze the field or item identity, original facts and author. Temporary geometry is a replaceable Live value per gesture and creator. Draw both names on competing drags. A cancel discards the preview. On release keep the preview until the committed view catches up or the edit is refused.
3. Build one `PreparedEdit` per completed gesture or accepted take. Submit the same bytes and key on uncertain delivery. Recheck authorization and resource scope on the realm. Under the admission lock append a receipt and the history item in the same durable transaction as the change. Track actor, initiating principal, participants, affected stable paths, original and resulting facts, and commit id. Reconcile a lost acknowledgement by key before offering to repeat. Scope each submission to the verified caller and a realm issued admission window from the saved baseline. Bind the key to the frozen request including attribution. Keep receipts for the entire open window. Atomically retire the window before pruning its receipts and persist that boundary across restart. Check retained evidence first. A missing receipt from a retired window gives `Unknown` without attempting admission, even if the field has returned to its original value. Reconciliation only reads evidence. Test replay after eviction, restart and a change back to the original value.
4. For a human replacement, never rerun the gesture or sample on conflict. Show saved and proposed values. Allow an explicit new decision. Automatic replanning below is limited to repeatable operations whose intent does not depend on replacing an observed value.
5. Undo is an authorized inverse commit by id. Check the last writer on each touched path, including structural dependencies, under the same lock. Value equality alone misses another author changing a value and changing it back. Preserve unrelated edits, unset versus explicit defaults, formulas, stable list positions and repairs. Redo guards the undo commit. A creator may undo their own game edit from the panel after the relevant authorization. Target selection alone grants no rights. Return a specific conflict or history unavailable when evidence is missing.

### What is built

`RealmAuthoringOwner` admits every edit and undo under one lock. `SurrealAuthoringStorage` saves the change, its receipt and its history in one transaction.

- **Caller.** The user or service id in the request subject is bound by the caller's own grant (`authoring_edit_commit` and `authoring_service_edit_commit` in `transport-routes.yaml`), so it is verified. Only a service may name `initiated_by` and `participants`. Each needs a kind and an id, and any kind is accepted. They are recorded and grant nothing.
- **Submission.** A caller names an attempt with a key and the admission window of the state it read. The receipt holds the digest of the whole request. An exact resend answers with its commit. The same key with another request gives `submission_reused`. Without a receipt, only a window the log still covers proves that nothing was saved. Past that the answer is `unknown_submission_error`, and nothing is admitted.
- **Lookup.** `QueryAuthoringSubmission` takes the key, the window and the digest of the request, and only reads. A later save under the same key never answers for an earlier one.
- **History.** The realm remembers its newest 1024 commits, each with its actor, position, changes at stable locations and what the realm wrote along. A receipt lives as long as its commit.
- **Empty commits.** A save that leaves every value as it was is a commit without changes. It has a receipt, takes a place in the log and can be undone once.
- **Undo.** `UndoAuthoringCommit` takes a whole commit back as a new commit, or nothing. It is refused when a later commit wrote what it relies on, even with the same value again (`changed_by`), when a saved value is not what the commit left (`differs`), and when a link, value or formula it does not write would break (`relied_on`), naming where. Content that was broken before does not count. A formula gets back the references it had, by identity, so a renamed target is still found and a new resource with the old name is not. A deleted target refuses the undo with `target_resource_missing`. An undone commit answers `already_undone_error` with the commit that undid it; undoing that one is the redo.
- **Who may undo.** Only the principal that made the commit, and for a service only in the name of the same `initiated_by`. Undoing a game edit from the panel needs a verified link between the two identities and is not built.
- **Scoped reads.** `QueryAuthoringState` takes `AuthoringScope`: `whole`, or a list of resources, which returns those resources, every link at either end of them and the ids that do not exist, without findings. A save names the scope of its reply the same way. A scope reads no links of other resources, and an empty scope reads none.
- **Hints.** `AuthoringChanged` names recent commits with their actor and resources, at most 16 commits and 64 resources, and says when it left something out. It can be lost, merged or repeated, so clients only use it to decide to read again.

An engine reaches this through `RealmAuthoring` in `typewriter-api`, which every engine part can inject:

```kotlin
interface RealmAuthoring {
    fun follow(resources: Set<ResourceId>): Flow<SavedState>
    suspend fun read(resources: Set<ResourceId>): EditBaseline
    suspend fun <R> edit(
        reads: EditReads,
        initiatedBy: PrincipalId? = null,
        participants: List<PrincipalId> = emptyList(),
        block: suspend context(EditContext) () -> R,
    ): EditOutcome<R>
}

val gesture = saved.baseline.reads()                       // on grab
val grabbed = context(gesture) { BookDraftType.draft(book) }
authoring.edit(gesture, initiatedBy = player) { ... }      // on release
```

- **One gesture, one `reads()`.** The edit relies on everything its gesture read, from the grab on, also when it writes somewhere else. Two gestures on one shared baseline never refuse each other for what the other looked at.
- **Sharing.** Readers of the same resources share one request while it is on its way. Followers of the same resources share one observation, which ends with the last of them. An edit and a hint stop later readers from joining an older request. A read without a connection fails at once with `AuthoringUnavailable`.
- **Following.** It subscribes before it reads, reads again on a hint and at least every 20 seconds, and reports a state it could not refresh as not fresh.
- **Unknown.** `EditOutcome.Unknown` keeps the frozen request, to look up or to send again as it was. The panel does the same: an autosave resends the same request, and once the realm answers that it no longer knows, the panel keeps the work and its reservations and sends nothing until the user retries or refreshes.

### Not built

- The generated `Saved<T>` binding of an editor activity, with its preview on release.
- Captures and takes that write through this path.
- Undo across a user's panel and game identities, and undo in the panel.
- Tier A for services that know only the catalog: untyped paths, `valueFromJson`, automatic replanning, and scopes by type.

## Problem

Today only the panel writes authored state, and only the panel knows how:

- The contract is general. `PreparedEdit{catalog, expectations, intents}` (`skir-src/editor/v1/authoring.skir` `PreparedEdit`) carries ordered `EditIntent`s (`authoring.skir` `EditIntent`) and the original facts they relied on (`authoring_facts.skir` `EditExpectation`). Admission (`RealmAuthoringOwner.kt` `admit`) compares facts, plans, derives the **required** guards itself (`EditExpectations.kt` `requiredExpectations`) and rejects any edit that lacks one with `missing_expectation` (also in `admit`).
- The knowledge to build a valid edit lives in two places: the panel's Dart model (`panel/lib/authoring/application/authoring_expectations.dart`, `realm_edit_model.dart`) and the realm's in process path (`WorkingViewEditContext`, `AuthoringPlanningSession`, used by `RealmStructureProvisioning.kt` `ensure`). Neither is usable by another service.
- Reads are all or nothing. `QueryAuthoringState` (`authoring.skir` `QueryAuthoringState`, `AuthoringState.findings`) returns every resource and link of the realm and every finding set with findings, an unfinished outcome, or an outdated status, each judged against the reply's view first (`FindingFreshness.kt` `forReply`); a check missing from the list has no findings known: it is clean, or it has not run yet. A set's evidence is `CheckEvidence` (`checking.skir` `CheckEvidence`): `fact` entries hold an `EditExpectation` an editor can judge, `scope` entries record a name lookup only the realm judges.
- Only `organization_member` (a panel user) may call the authoring routes (`transport-routes.yaml:465-525`).
- The realm does not know who committed. Realm routes have no caller identity in the subject, and handlers see only `IncomingUnaryCall{address, request, headers, ...}` (`CommunicatorRouter.kt` `IncomingUnaryCall`).

Two kinds of clients need to write:

1. **Generic services** (a future MCP server). Only the catalog and the wire contracts; no generated Kotlin types for extension entries.
2. **Engine and extension code** (Paper, in game tools, recording). KSP generated types for every entry and record; they want typed, ergonomic helpers.

## Overview

| Tier | Who uses it | Knows | Gives |
| --- | --- | --- | --- |
| Actor | every commit | transport credential | verified principal plus on behalf chain |
| A: generic SDK *(proposed module `typewriter-authoring-client`)* | any Kotlin service; wire shape for other languages | catalog only | scoped reads, path writes, catalog driven values, guards, commit, rerun, batching |
| B: generated helpers | engines, extensions | KSP types | typed drafts, native encode, typed create and insert |

Tier B adds no new mechanism: it is codegen over tier A, the same way `XDraft.setX` (generated by `DraftEmitter.kt:139-163`) is codegen over `EditContext.set`.

The core move: **extract the realm's in process edit machinery into a shared library** and make it work over a scoped view. Realm provisioning, operations, the SDK and the engines then build edits with the same code that admission uses to check them.

## The actor

### Principles

- The **principal** is derived server side from the transport credential. A payload never names its own principal.
- A principal is open: `kind` plus `id`. User, service, host and future kinds fit with no contract change.
- **Initiated by** is a plain statement a trusted service adds (the player behind an in game capture). It is recorded for history and display, never used for authorization: a service that may write anything gains nothing by lying about it.
- A service acting for a user (an MCP server) logs in as that user through delegated login, so its principal is the user and needs no special case.
- Permission checks for a player's in game writes happen in the engine, which knows the player, before it writes.

### How the backend already knows the caller

- Panel connections: the permission component grants the user's own scope and reply inbox (`backend/access/auth-typewriter-permissions/src/users.rs:95-127`, `panel_reply_inbox_prefix(&actor, ...)`).
- Services: grants come from the service's messaging scope; an owned realm gives `realm_coordinator` and `realm_participant`, an attached realm gives `realm_participant` (`services.rs:171-189`).
- Roles declare a `personal` identifier that the grant generator binds into subjects (`transport-routes.yaml:19-23`; `services/protocol/skir-gen/src/routes/grants.ts:72-82`). `authenticated_user` and `organization_member` bind `user`; `registered_service` binds `service`; the realm roles bind nothing.

The broker enforces publish permissions. So a subject token bound from the caller's own grant **is** verified identity, as strong as the credential. The reply inbox is not: a publisher sets `reply_to` freely.

### Caller bound subjects

Use the existing `realm_actor` scope for users. Bind a service caller to its service id as well as the organization and realm. Pass the authenticated service id through `grant_realm` in the permission component. Use the same admission path for each caller. Apply these checks to scoped reads, commits, reconciliation and history. The following sketch illustrates the binding. The generator spelling is open.

```yaml
roles:
  realm_participant: { side: service, tenant: [organization, realm], personal: service }   # proposed: personal added
  realm_coordinator: { side: service, tenant: [organization, realm], personal: service }   # proposed: personal added

  - name: authoring_edit_commit
    scope: realm
    caller: bound                                        # proposed
    callers: [{ role: organization_member }, { role: realm_participant }]
    server: { role: realm_coordinator }
```

```
service.to.{realm}.organization.{organization}.realm.by.user.{user}.editor.authoring.edit.commit
service.to.{realm}.organization.{organization}.realm.by.service.{service}.editor.authoring.edit.commit
```

Each role's grant binds its own personal token, so a service cannot publish under another service or a user. The router parses the token into the call:

```kotlin
data class IncomingUnaryCall<Address : Any, Request : Any, Response : Any>(
    val address: Address,
    val request: Request,
    val caller: PrincipalId?,          // proposed: present on caller bound routes
    val headers: MessageHeaders,
    // ...
)
```

A new principal kind (a host, a future agent kind) is a new identity in the generator (`manifest.ts:25-30`, `subject.ts:4`) and a grant in the permission component. The Skir contract does not change.

### Skir sketch

Reuse the existing `PrincipalId` from `service/v1/session.skir` across sessions and authoring. Move its declaration to a common package if required. Only the transport supplies the authenticated caller.

`editor/v1/authoring.skir` additions *(proposed)*:

```skir
/// Who made a change: the transport derived principal, plus who initiated it when a service says so.
struct Actor {
  principal: PrincipalId = 0;
  initiated_by: PrincipalId? = 1;
}

struct AuthoringReceipt {
  commit: CommitId = 0;
  state: AuthoringState = 1;
}

method CommitPreparedEdit(
  struct {
    edit: PreparedEdit = 0;
    submission: string = 1;  // includes the admission window from the saved baseline
    initiated_by: PrincipalId? = 2;  // accepted only from service principals
  }
): enum {
  committed: AuthoringReceipt = 1;
  conflict_error: [ExpectationConflict] = 2;
  rejected_error: [ValueProblem] = 3;
  catalog_changed_error: CatalogGeneration = 4;
  invalid_error: AuthoringInvalid = 5;
  internal_error: InternalError = 6;
  forbidden_error = 7;
  unknown_submission = 8;
} = 940203;

struct ChangedCommit {
  commit: AuthoringCommitId = 0;
  actor: AuthoringActor = 1;
  resources: [ResourceId] = 2;
}

struct AuthoringChanged {
  generation: CatalogGeneration = 0;
  commits: [ChangedCommit] = 1;
  more: bool = 2;
}
```

- `PreparedEdit` stays as is: it is also embedded in `TypeArgumentChangePreview` and `PreparedEditReady`, where an actor makes no sense.
- Examples: a panel user: `Actor{user:u1}`. An engine committing a player's capture: `Actor{service:paper-1, initiated_by: protagonist:abc}`. An MCP server: it logs in as the user, so `Actor{user:u1}`. Realm provisioning in process: `Actor{service:<realm service>}`.
- `initiated_by` from a non service principal is `forbidden_error`.
- `forbidden_error` also covers a later realm side policy on which principals may author (team management, beta).

### Alternatives considered

| Option | Verdict |
| --- | --- |
| Actor enum (panel user, player, engine) | rejected by the brief; every new kind changes the contract |
| Principal in the payload, trusted | spoofable |
| Reply inbox as identity | spoofable, `reply_to` is free |
| Backend signed token in the payload (JWT from the permission component) | works and is transport independent; needs key distribution to realms and expiry handling. Keep as fallback if subject binding meets limits |
| NATS server side request info headers | ties identity to NATS account layout; auth callout users are not separate accounts today |

## Tier A: generic SDK

### Shared machinery

Move from `services/runtime/realm` into the proposed module `services/sdk/typewriter-authoring-client` (or into `typewriter-api`, see open questions):

- `requiredExpectations` and `sameFact` (`edit/EditExpectations.kt:24-195`)
- `AuthoringPlanningSession` and `AuthoringMutationPlanner` (`edit/AuthoringPlanningSession.kt`, `edit/AuthoringMutationPlanner.kt`)
- `WorkingViewEditContext` (`edit/WorkingViewEditContext.kt`), generalized from `AuthoringView` to `AuthoringBaseline` *(proposed interface)*: catalog, observation id, the resources in scope, their links
- the parts of `ResourceValueMapper` and `AuthoringFacts` that read values and links

Admission keeps calling the same `requiredExpectations`. Client and server can no longer drift.

### Kotlin API

```kotlin
package com.typewritermc.authoring.client // proposed

/** One realm, seen by one principal. Implementations: routed (any service) and in process (the realm itself). */
interface RealmAuthoring {                                            // proposed
    suspend fun catalog(): AuthoringCatalog
    suspend fun read(scope: AuthoringScope): ScopedRead
    suspend fun prepare(target: PreparationTarget, supplied: DataValue? = null): PrepareValueResult
    suspend fun commit(edit: PreparedEdit, submission: String, initiatedBy: PrincipalId? = null): CommitPreparedEditResponse
}

/** The checked catalog of one generation, built from FetchEditorCatalog. */
class AuthoringCatalog(                                               // proposed
    val generation: CatalogGeneration,
    val checked: CheckedCatalog,
    val relations: List<RelationContract>,
) {
    fun type(id: TypeDefinitionId, arguments: List<TypeUse> = emptyList()): NamedTypeUse
    fun schema(use: TypeUse): Resolution<CheckedType>
    fun schemaAt(record: AuthoringRecord, path: ValuePath): Resolution<CheckedType>
    fun concreteForms(of: TypeDefinitionId): List<NamedTypeUse>
}

/** Converts portable JSON (what an MCP tool receives) to a DataValue of [expected], with schema problems. */
fun AuthoringCatalog.valueFromJson(expected: TypeUse, json: JsonElement): ValueResult            // proposed
fun AuthoringCatalog.validate(expected: TypeUse, value: DataValue): List<ValueProblem>          // proposed

sealed interface ValueResult {                                        // proposed
    data class Valid(val value: DataValue) : ValueResult
    data class Invalid(val problems: List<ValueProblem>) : ValueResult
}

/**
 * Scoped planning reads once by default. Only opt in to replanning repeatable operations.
 * For a gesture use the baseline overload below. A resend keeps the key and bytes unchanged.
 */
suspend fun <R> RealmAuthoring.edit(                                  // proposed
    scope: AuthoringScope,
    initiatedBy: PrincipalId? = null,
    attempts: Int = 1,
    block: suspend context(AuthoringTransaction) () -> R,
): EditOutcome<R>

// Saved reads supply the original facts. Each gesture adds its own stable submission key.
// Admission derives required guards and checks access again even for client supplied facts.
suspend fun <R> RealmAuthoring.edit(
    baseline: EditBaseline,
    initiatedBy: PrincipalId? = null,
    block: suspend context(AuthoringTransaction) () -> R,
): EditOutcome<R>

sealed interface EditOutcome<out R> {                                 // proposed
    data class Committed<R>(val result: R, val commit: CommitId) : EditOutcome<R>
    data class Unknown(val submission: String) : EditOutcome<Nothing>
    /** Invalid edit, conflicts after every attempt, or no right to write; `problems` is empty unless the edit was invalid. */
    data class Refused(val message: String, val problems: List<ValueProblem>) : EditOutcome<Nothing>
}
```

An authoring block prepares one edit. The realm decides admission, records the commit identity and returns the saved view. While evidence remains, a repeated submission with identical input returns the same commit identity even if the current view has advanced. Surface an unresolved submission separately from refusal. Do not lose or resample a gesture when a reply disappears.

The transaction is the existing `EditContext` (`typewriter-api/.../authoring/EditContext.kt`) plus untyped path access. Because it **is** an `EditContext`, every generated `XDraft.setX` works inside it unchanged.

```kotlin
interface AuthoringTransaction : EditContext {                       // proposed
    val authoringCatalog: AuthoringCatalog

    /** Untyped reads; each records a value expectation. */
    fun value(at: ValueLocation): DataValue?
    fun record(id: ResourceId): AuthoringRecord?
    fun items(at: ValueLocation): List<ListItem>
    fun resources(type: TypeDefinitionId): List<ResourceId>

    /** Untyped writes; checked against the catalog and the staged graph before commit. */
    suspend fun set(at: ValueLocation, value: DataValue)
    suspend fun insert(at: ValueLocation, value: DataValue, after: ItemId? = null): ItemId
    suspend fun create(type: NamedTypeUse, fields: Map<String, DataValue> = emptyMap(), id: ResourceId = ResourceId.random()): ResourceId
    suspend fun createRecord(type: NamedTypeUse, fields: Map<String, DataValue> = emptyMap()): DataValue
}

/** Path building on top of the existing ValueLocation helpers (TypedPath.kt). */
fun ResourceId.at(vararg fields: String): ValueLocation =            // proposed
    fields.fold(ValueLocation.of(this)) { location, name -> location.field(name) }
```

- `create` and `createRecord` call the realm's `PrepareValue` (`catalog.skir:352-354`, route `editor_value_prepare`) for defaults, then overlay `fields`. Native defaults are code inside extension artifacts; only the realm and hosts with those artifacts can run them. A host with generated bindings prepares locally with `DefaultInitializationRuntime` as `RealmStructureProvisioning.kt:122-129` does.
- `ItemId`s are allocated client side, deterministic per attempt, as `WorkingViewEditContext.insert` does today.
- **Batching** is the block: everything staged before it returns is one `PreparedEdit`, one atomic commit.

### Guard collection

At the end of the block:

```kotlin
val (edit, plan) = session.finish()
val required = baseline.facts.requiredExpectations(edit, plan)
edit.copy(expectations = (capturedReads.observations() + required).distinct())
```

This is `WorkingViewEditContext.finish()` unchanged, over a scoped baseline. The scoped read must contain every fact `requiredExpectations` touches: each written resource, the configuration chain and value of each written location, and, for a delete, the links its cascade and restrict policies read (`AuthoringMutationPlan.deletionReads`). Every other link a preparation decides on is a read it records itself. The scope request therefore widens to "resources written, plus the links a delete cascades through or is restricted by" (see below).

### Wire: scoped reads

Replace the request of `QueryAuthoringState` rather than add a method; the panel asks for `all`.

```skir
enum AuthoringScope {                                                // proposed
  all = 1;
  resources: [ResourceId] = 2;
  /// Every resource whose configuration is a concrete form of one of these definitions.
  types: [TypeDefinitionId] = 3;
}

method QueryAuthoringState(
  struct {
    generation: CatalogGeneration = 0;
    scope: AuthoringScope = 1;
    include_findings: bool = 2;
  }
): enum {
  state: AuthoringState = 1;
  catalog_changed_error: CatalogChanged = 2;
  internal_error: InternalError = 3;
} = 940201;

struct AuthoringState {
  generation: CatalogGeneration = 0;
  resources: [AuthoringResource] = 1;
  /// Every projection touching a returned resource, including links to resources outside the scope.
  links: [LinkProjection] = 2;
  findings: [FindingSet] = 3;
  confirmed_observation: AuthoringObservationId = 4;
  /// Requested ids that do not exist; a valid observation for exists guards.
  absent: [ResourceId] = 5;
}
```

Finding a resource by name is `ReadCollection` (`collection.skir`) over the authored resources; a client searches, then reads the found resources by id.

## Tier B: generated helpers

### Example declarations

```kotlin
@TypewriterType(id = "b0000000000000000000000000000101")
data class TeleportActionEntry(
    val to: Var<Position, MemberContext>,
    override val triggers: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
) : ActionEntry

@TypewriterType(id = "b0000000000000000000000000000102")
data class RoadNetwork(
    val nodes: List<RoadNode> = emptyList(),
    val edges: List<RoadEdge> = emptyList(),
) : Resource

@TypewriterType(id = "b0000000000000000000000000000103")
data class RoadNode(
    val position: Position,
    val radius: Double = 1.0,
)
```

### What KSP emits

Existing today: `TeleportActionEntryDefinition`, `TeleportActionEntryFields` (one `TypedPath` per field, `FieldsEmitter.kt`), `TeleportActionEntryDraft` with `to` as `Availability<...>` and `setTo`/`clearTo` (`DraftEmitter.kt:66-163`), and the native binding (`NativeBindingEmitter.kt`, which already has `encode`; `NativeBinding.encode` is in `NativeBindingRegistry.kt:32-40`).

New *(proposed)*, emitted into the same file:

```kotlin
// Resource lookup and typed creation for every non generic resource declaration.
context(reads: AuthoredReads)
fun TeleportActionEntry.Companion.draft(id: ResourceId): Availability<TeleportActionEntryDraft> =
    reads.resourceDraft(id, TeleportActionEntryDefinition.use, ::TeleportActionEntryDraft)

context(edits: EditContext)
suspend fun TeleportActionEntry.Companion.create(
    value: TeleportActionEntry,
    id: ResourceId = ResourceId.random(),
): TeleportActionEntryDraft = edits.createNative(id, TeleportActionEntryDefinition.use, value, ::TeleportActionEntryDraft)

// One insert per list field; RoadNodeDraft is the existing record draft with setPosition and setRadius.
class RoadNetworkDraft internal constructor(/* existing */) : ResourceDraft {
    // existing: val nodes: Availability<DraftList<RoadNodeDraft>>, setNodes, clearNodes

    context(edits: EditContext)
    suspend fun insertNodes(value: RoadNode, after: ItemId? = null): ItemId =
        edits.insert(binding.collectionPath(RoadNetworkFields.nodes), after, edits.encode(RoadNodeDefinition.use, value))

    context(edits: EditContext)
    suspend fun removeNodes(item: ItemId) = edits.remove(binding.collectionPath(RoadNetworkFields.nodes), item)

    context(edits: EditContext)
    suspend fun moveNodes(item: ItemId, after: ItemId?) = edits.move(binding.collectionPath(RoadNetworkFields.nodes), item, after)
}
```

Hand written support in `typewriter-api` *(proposed)*: `AuthoredReads.resourceDraft`, `EditContext.createNative`, `EditContext.encode` (looks up the binding in the transaction's catalog, as `WorkingViewEditContext.set` does at `:73-87`), `DraftBinding.collectionPath`, `ResourceId.random()`, and `Var.value(x)` for the `Value(value)` stored form of [formula-language.md](formula-language.md#stored-form).

`Var` fields need nothing special: `setTo(Var.value(position))` encodes through the `Var` binding. A generated `setToValue(position)` shortcut is possible but doubles every setter; left open.

## Worked examples

### 1. MCP service: set a field by path, create an entry (catalog only)

```kotlin
class AuthoringTools(private val realm: RealmAuthoring) {
    suspend fun setField(resource: ResourceId, path: List<String>, json: JsonElement): ToolResult {
        val outcome = realm.edit(AuthoringScope.resources(listOf(resource))) {
            val at = resource.at(*path.toTypedArray())
            val record = record(resource) ?: return@edit ToolResult.notFound(resource)
            val expected = when (val schema = authoringCatalog.schemaAt(record, at.path)) {
                is Resolution.Ready -> schema.value.use
                is Resolution.Invalid -> return@edit ToolResult.unknownField(path, schema.diagnostics)
            }
            when (val value = authoringCatalog.valueFromJson(expected, json)) {
                is ValueResult.Valid -> set(at, value.value).let { ToolResult.ok(at) }
                is ValueResult.Invalid -> ToolResult.invalid(value.problems)
            }
        }
        return outcome.toToolResult()
    }

    suspend fun createEntry(type: TypeDefinitionId, fields: Map<String, JsonElement>): ToolResult {
        val catalog = realm.catalog()
        val use = catalog.type(type)
        val values = fields.mapValues { (name, json) ->
            val field = catalog.fieldType(use, name) ?: return ToolResult.unknownField(listOf(name))
            (catalog.valueFromJson(field, json) as? ValueResult.Valid)?.value ?: return ToolResult.invalidField(name)
        }
        return realm.edit(AuthoringScope.resources(emptyList())) {
            ToolResult.created(create(use, values))
        }.toToolResult()
    }
}
```

The MCP service logs in as the user, so its commits carry the user as principal. `catalog.fieldType` *(proposed)* reads `AppliedSchema.fields`. The tool layer never sees `EditExpectation`.

### 2. In game capture: write the player's Position into a field

Common captures use the core `Capture` event ([capture.md](capture.md)); this form is for custom steps.

```kotlin
class CapturePositionTool(private val realm: RealmAuthoring) {
    suspend fun capture(player: PaperPlayer, entry: ResourceId, origin: Origin, gesture: EditReads) {
        val position = player.bukkit.location.fromPlatform<Position>()
        val outcome = realm.edit(
            reads = gesture,
            initiatedBy = origin.principal,
        ) {
            when (val draft = TeleportActionEntry.draft(entry)) {
                is Availability.Available -> draft.value.setTo(Var.value(position))
                is Availability.Unavailable -> error("Entry $entry is not a teleport action")
                is Availability.Failed -> error(draft.diagnostic.toString())
            }
        }
        when (outcome) {
            is EditOutcome.Committed -> player.sendMessage("Captured position into ${entry.value}")
            is EditOutcome.Unknown -> player.sendMessage("Checking the original submission")
            is EditOutcome.Refused -> player.sendMessage("Capture refused: ${outcome.message}")
        }
    }
}
```

The tool runs from a handler that asks for `origin: Origin` and passes it on, so `initiatedBy = origin.principal` names whoever caused the occurrence ([events-and-handlers.md](events-and-handlers.md)). Capturing a type's value is an event owned by that type, such as `CaptureLocation` ([panel-engine-communication.md](panel-engine-communication.md) question 6); this tool only shows the write. The panel needs no open tab; `AuthoringChanged{actor}` tells open panels who changed the entry.

### 3. Road network tool: insert and update node records

```kotlin
class RoadNetworkTool(private val realm: RealmAuthoring, private val network: ResourceId) {
    suspend fun addNode(at: Position, after: ItemId?, baseline: EditBaseline): EditOutcome<ItemId> =
        realm.edit(baseline) {
            val draft = RoadNetwork.draft(network).orThrow()
            draft.insertNodes(RoadNode(position = at), after = after)
        }

    suspend fun moveNode(node: ItemId, to: Position, baseline: EditBaseline) =
        realm.edit(baseline) {
            val nodes = RoadNetwork.draft(network).orThrow().nodes.orThrow()
            nodes.item(node).orThrow().setPosition(to)
        }

    suspend fun widen(nodesToWiden: Set<ItemId>, radius: Double) =
        realm.edit(AuthoringScope.resources(listOf(network))) {
            val nodes = RoadNetwork.draft(network).orThrow().nodes.orThrow()
            nodes.items().orThrow().filter { it in nodesToWiden }.forEach { id ->
                nodes.item(id).orThrow().setRadius(radius)
            }
        }
}
```

`widen` stages one `set_value` per node; all of them commit together or none do.

### 4. NPC recording: one batched commit on acceptance

```kotlin
// Single track example. Stop freezes samples for review. Accept uses the original baseline.
suspend fun RealmAuthoring.accept(
    cinematic: ResourceId,
    baseline: EditBaseline,
    operator: PrincipalId,
    segment: NpcRecordingSegment,
) = edit(baseline, initiatedBy = operator) {
    val draft = CinematicEntry.draft(cinematic).orThrow()
    val last = draft.segments.orThrow().items().orThrow().lastOrNull()
    draft.insertSegments(segment, after = last)
}
```

Keep review data until the commit is confirmed or explicitly discarded. Submit all accepted tracks together under the same take id with contributor attribution. For large takes follow the [staging and size limits](scenes.md#timing-and-recovery).

### 5. Concurrent edits

Two builders add road nodes after the same node at the same moment.

```kotlin
val first = async { tool.addNode(firstPosition, after = n2, baseline = firstGrab) }
val second = async { tool.addNode(secondPosition, after = n2, baseline = secondGrab) }
```

What happens:

1. Each insert guards only its `after` anchor: `exists{at: network.nodes + ItemPathSegment(n2), expected: true}`. This is the **required** guard for `insert`, so a client could not omit it; nothing guards the whole list.
2. Both commit; neither conflicts. The two new nodes land after `n2` in commit order.
3. A removed anchor gives `conflict_error`. Preserve the proposed insertion until the author chooses a new anchor. Never silently move a gesture.
4. A conflict returns `Refused`. A lost reply leaves the original submission key available for reconciliation. Prove that recovering the first insert after losing its reply leaves exactly two new nodes.

Rule (as for transaction functions): every decision that depends on authored state belongs inside the block.

### 6. Failures

```kotlin
when (val outcome = tools.setField(entry, listOf("to", "wrold"), json)) {
    // Unknown field: caught before commit by the catalog (schemaAt), no network write.
    is ToolResult.UnknownField -> reply("No field ${outcome.path.joinToString(".")} on ${entry.value}")
    else -> reply(outcome.toString())
}

val outcome = realm.edit(AuthoringScope.resources(listOf(entry))) {
    set(entry.at("weight"), DataValue.wrapStringValue("heavy"))   // text in a number field
}
when (outcome) {
    // Refused by the planner or admission: invalid intent, a new problem in a value or link the edit wrote, missing
    // guard, no right to write.
    is EditOutcome.Unknown -> reconcile(outcome.submission)
    is EditOutcome.Refused -> log.warn(outcome.message)
    is EditOutcome.Committed -> Unit
}
```

A save is refused only for a new problem in a row it wrote: a value misfit or a link problem at or under a value row the save changed. A problem with the same code at the same location before the save is old and never refuses, so a link that was already broken does not block an unrelated edit to its holder. A problem at a row the save did not write, such as a link whose verdict changed because its target changed, is a content finding that blocks publish. Every link problem the graph's link judgements hold (`unknown_endpoint`, `target_resource_missing`, `target_resource_type_mismatch`, `opposite_occurrence_mismatch`, ...) is such a finding, with error severity, at the link on the resource that holds it, wherever the link is; it is the one source of link problems, and the publication compiler reads only the links the graph judged whole. So a shard's ownership closure follows judged links: the compiler (`OwnershipClosureCompiler`) reads each owned resource, its owners and its edges node by node from the graph's link judgements, as search reads its closure, and a resource reached only through a broken ownership link stays out of its owner's shard while that link blocks publish. One save that drops a field from a type and writes a value under that field is refused (`unknown_field`), since the value it wrote is new and does not fit; written as two saves, the second commits, since its value was already a misfit there.

Broken structure never refuses an edit. Deleting a realm section, leaving a resource without an owner, exceeding a relation's cardinality or closing a cycle of an acyclic relation commits, and the realm reports it as a content finding with error severity (`owner_required`, `singleton_required`, `relation_cycle`, ...) that blocks publish until an author fixes it.

A catalog change returns `catalog_changed_error` and the current generation. Refresh the catalog and read scope. A human gesture must be reviewed against the new schema. Replan only operations declared repeatable.

A missing guard (`missing_expectation`) means a client bug in a non SDK client; the SDK cannot produce it because it uses the same `requiredExpectations` as admission. A scoped read that missed a fact (for example a link outside the scope) is the one exception, covered by the scope widening rule.

## What changes in existing code

| Where | Change |
| --- | --- |
| `skir-src/service/v1/session.skir` | Share `PrincipalId` with authoring |
| `skir-src/editor/v1/authoring.skir:85-91` | `AuthoringState.absent` |
| `authoring.skir:183-185` | `AuthoringChanged.actor`, `.resources` |
| `authoring.skir:226-234` | `QueryAuthoringState` takes `AuthoringScope`, `include_findings` |
| `authoring.skir:255-263` | `CommitPreparedEdit` request struct with `initiated_by`; `forbidden_error` |
| `authoring.skir` (new decls) | `Actor` |
| `authoring.skir` (new decls) | `AuthoringCommit` and `ValueChange`, the realm commit history ([panel-engine-communication.md](panel-engine-communication.md) question 12) |
| `skir-src/editor/v1/authoring_facts.skir:34-58` | `EditExpectation.exists` already guards item existence; list operations guard only the items they name ([panel-engine-communication.md](panel-engine-communication.md) question 12) |
| representation and value contracts, `StandardTypes.kt` | `value_location` representation and `DataValue.value_location`; `BoundPath<T>` as a standard generic type ([panel-engine-communication.md](panel-engine-communication.md), Draft) |
| `services/protocol/transport-routes.yaml:19-23` | `personal: service` on `realm_coordinator`, `realm_participant` |
| `transport-routes.yaml:365-397, 465-525` | `realm_participant` callers on catalog fetch, value prepare, state query, edit commit, search; `caller: bound` on edit commit |
| `services/protocol/skir-gen/src/routes/manifest.ts:118-123`, `subject.ts:146-148`, `grants.ts:72-82` | `caller: bound` key, `by.<kind>.{id}` subject tokens, grants binding them |
| `services/platform/messaging/.../CommunicatorRouter.kt:103-110` | `IncomingUnaryCall.caller` |
| `services/runtime/realm/.../routes/AuthoringRoutes.kt:48-53, 56-87` | pass `Actor` to commit; filter the view by scope |
| `.../edit/RealmAuthoringOwner.kt` | built: admission with the caller, receipts, history, undo and the commits `AuthoringChanged` names |
| `.../edit/EditExpectations.kt`, `AuthoringPlanningSession.kt`, `AuthoringMutationPlanner.kt`, `WorkingViewEditContext.kt`, parts of `authoring/ResourceValueMapper.kt`, `authoring/AuthoringFacts.kt` | move to the shared module over `AuthoringBaseline` |
| `.../edit/RealmStructureProvisioning.kt:58-62` | use `InProcessRealmAuthoring.edit` *(proposed)* with the realm's own principal |
| `services/sdk/typewriter-api/.../authoring/EditContext.kt` | `createNative`, `encode`; `AuthoredReads.resourceDraft` |
| `services/sdk/typewriter-codegen/.../emit/DraftEmitter.kt:66-163` | `Companion.draft`, `Companion.create`, `insertX`/`removeX`/`moveX` for list fields; fixtures in `src/test/fixtures/accepted` |
| `backend/access/auth-typewriter-permissions/src/services.rs:171-189` | grant the bound `by.service.{service}` subjects (generated grants) |
| `panel/lib/authoring/application/authoring_resource_repository.dart:164-176` | wrap `PreparedEdit` in the new request; query with `AuthoringScope.all` |

## Costs

- **Extraction** is the largest item: about 1,000 lines of realm edit code plus the read helpers it depends on (`authoring/` is about 4,400 lines; only part moves). It must lose its dependency on the full `AuthoringView`.
- **Scoped planning is weaker than admission.** A rule that needs facts outside the scope (a link judged against a resource the client did not read) can only be checked by the realm. The client planner reports what it can; admission stays authoritative, and such rejections arrive as `Refused` after a round trip. Structure rules that need the whole realm (`singleton_exists`, relation cycles across unread resources) are not refusals: the realm reports them as findings after the commit.
- **List guards.** Built (Open 8): list operations guard only the items they name through `EditExpectation.exists`. An insert guards its `after` anchor, a remove its item, a move its item and anchor, and a write under an item guards each item its path passes through; nothing guards a whole list. A new counterpart that joins a collection names no item and guards none there; one that fills a single slot guards the value it replaces.
- **Transport generator work** for caller bound subjects, plus a second principal kind in grants.
- **`valueFromJson`** is a new converter over every `ResolvedRepresentation` (scalar, record, sequence, mapping, link, named wrappers).
- **`EditorCatalog` to `CheckedCatalog`**: a generic client needs a checked catalog. Whether `FetchEditorCatalog` carries enough to build `DefaultCheckedCatalog` needs verification.

## Open questions

1. Settled 2026-11-01 ([panel-engine-communication.md](panel-engine-communication.md) question 11): `organization_member` and `realm_participant` may commit, through the existing route roles; per player rights are engine deny handlers; per user permissions are team management (beta).
2. **Delegated login for services.** How a service such as an MCP server logs in as a user (OAuth style delegation through the backend).
3. Settled 2026-11-01 ([panel-engine-communication.md](panel-engine-communication.md) question 12): a realm commit history (`AuthoringCommit` with actor, session, and before and after values) stores attribution and drives undo.
4. Settled 2026-11-04: a new `authoring` module holds the shared machinery; the realm and engines depend on it, the same pattern as `formula`. Extensions see only `RealmAuthoring` and `EditContext` in `typewriter-api`, with no transport client.
5. Settled 2026-11-04: no generated `Var` shortcut. `setTo(Var.value(...))` stays until tools show it repeating.
6. Settled 2026-11-04: a scoped read returns no findings, because engines do not use them.
7. Settled 2026-11-04: an engine fetches the editor catalog on its first `edit` and caches it per `CatalogGeneration`, the same path as any other service. An engine that never writes never fetches it. Binding from the running publication was rejected: a second path, and writes fail whenever the editor catalog has moved ahead of the publication.
8. Settled 2026-11-01 ([panel-engine-communication.md](panel-engine-communication.md) question 12): list operations guard only the items they name through the existing `EditExpectation.exists`.

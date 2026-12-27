import { describe, expect, test } from "bun:test";

import { bucketGrants, grantSubject, grantText, routeGrants } from "../src/routes/grants.js";
import { parseManifest } from "../src/routes/manifest.js";
import { routeChannels, SubjectTemplate } from "../src/routes/subject.js";
import { committedManifest, manifestSource } from "./support.js";

const manifest = (routes: string, components: readonly string[]) =>
  parseManifest(manifestSource(routes, components), "routes.yaml");

const { roles } = manifest("", []);
const role = (name: string) => roles.get(name)!;
const granted = (subject: string, name: string, receivesFromOthers = false) =>
  grantText(grantSubject(SubjectTemplate.parse(subject), role(name), receivesFromOthers));

/** Every grant of each route of an inline manifest, as `role direction subject`. */
function grants(routes: string, components: readonly string[] = []): string[] {
  const parsed = manifest(routes, components);
  return parsed.routes.flatMap((route) =>
    routeGrants(routeChannels(route, parsed.roles), parsed.roles).map(
      (grant) => `${grant.role} ${grant.direction} ${grantText(grant.tokens)}`,
    ),
  );
}

describe("grant rule", () => {
  test("an organization member reaches every realm of its organization", () => {
    expect(granted("service.to.{realm}.organization.{organization}.realm.editor.catalog.fetch", "organization_member")).toBe(
      "service.to.*.organization.{organization}.realm.editor.catalog.fetch",
    );
  });

  test("a subscriber to other publishers' events receives every publisher in its tenant", () => {
    expect(granted("typewriter.presence.organization.{organization}.user.{user}", "organization_member", true)).toBe(
      "typewriter.presence.organization.{organization}.user.*",
    );
    expect(granted("typewriter.presence.organization.{organization}.user.{user}", "organization_member")).toBe(
      "typewriter.presence.organization.{organization}.user.{user}",
    );
  });

  test("a personal identifier stays bound on its own updates", () => {
    expect(granted("cloud.from.user.{user}.organizations.changed", "authenticated_user")).toBe(
      "cloud.from.user.{user}.organizations.changed",
    );
  });

  test("service roles keep exact realm grants because realm is in their tenant", () => {
    expect(granted("service.from.{realm}.organization.{organization}.realm.rollout.command", "realm_participant")).toBe(
      "service.from.{realm}.organization.{organization}.realm.rollout.command",
    );
  });

  test("publishers publish, receivers subscribe and components get no grants", () => {
    expect(
      grants(
        `  - name: catalog_watch
    scope: realm
    callers: [{ role: organization_member }]
    server: { role: realm_coordinator }
    flow:
      kind: watch
      method: "editor/v1/catalog.skir:WatchEditorCatalog"
      operation: editor.catalog.invalidate
      request: editor.catalog.invalidate
      updates:
        payload: "editor/v1/catalog.skir:CatalogInvalidated"
        address: editor.catalog.invalidate
        delivery: { kind: transient }
  - name: permission_resolve
    scope: internal_component
    callers: [{ component: auth-callout }]
    server: { component: auth-typewriter-permissions }
    flow:
      kind: unary
      method: "access/v1/permission.skir:GetEntityPermission"
      operation: auth.permissions.panel
      request: auth.permissions.typewriter-panel
`,
        ["auth-callout", "auth-typewriter-permissions"],
      ),
    ).toEqual([
      "organization_member publish service.to.*.organization.{organization}.realm.editor.catalog.invalidate",
      "realm_coordinator subscribe service.to.{realm}.organization.{organization}.realm.editor.catalog.invalidate",
      "realm_coordinator publish service.from.{realm}.organization.{organization}.realm.editor.catalog.invalidate",
      "organization_member subscribe service.from.*.organization.{organization}.realm.editor.catalog.invalidate",
    ]);
  });

  test("a realm participant receives the panel events of every member of its organization", () => {
    expect(
      grants(`  - name: organization_presence
    scope: organization_actor
    publishers: [{ role: organization_member }]
    subscribers: [{ role: organization_member }, { role: realm_participant }]
    flow:
      kind: event
      payload: "organization/v1/presence.skir:PresenceEvent"
      operation: organization.presence
      address: presence.organization.{organization}.user.{user}
      delivery: { kind: transient }
`),
    ).toEqual([
      "organization_member publish typewriter.presence.organization.{organization}.user.{user}",
      "organization_member subscribe typewriter.presence.organization.{organization}.user.*",
      "realm_participant subscribe typewriter.presence.organization.{organization}.user.*",
    ]);
  });

  test("a free parameter stays open for every party, so any engine of a realm reaches every engine's inbox", () => {
    const parsed = parseManifest(
      manifestSource(
        `  - name: engine_event
    scope: realm
    callers: [{ role: realm_participant }]
    server: { role: realm_participant }
    flow:
      kind: unary
      method: "editor/v1/catalog.skir:FetchEditorCatalog"
      operation: engine.event
      request: engine.{engine}.event
`,
        [],
        "",
        ["engine"],
      ),
      "routes.yaml",
    );
    const granted = parsed.routes.flatMap((route) =>
      routeGrants(routeChannels(route, parsed.roles), parsed.roles).map(
        (grant) => `${grant.role} ${grant.direction} ${grantText(grant.tokens)}`,
      ),
    );
    expect(granted).toEqual([
      "realm_participant publish service.to.{realm}.organization.{organization}.realm.engine.*.event",
      "realm_participant subscribe service.to.{realm}.organization.{organization}.realm.engine.*.event",
    ]);
  });

  test("a realm actor route names its caller, and its server hears every member's requests", () => {
    expect(
      grants(`  - name: event_emit
    scope: realm_actor
    callers: [{ role: organization_member }]
    server: { role: realm_participant }
    flow:
      kind: unary
      method: "editor/v1/catalog.skir:FetchEditorCatalog"
      operation: event.emit
      request: event.emit.user.{user}
`),
    ).toEqual([
      "organization_member publish service.to.*.organization.{organization}.realm.event.emit.user.{user}",
      "realm_participant subscribe service.to.{realm}.organization.{organization}.realm.event.emit.user.*",
    ]);
  });

  test("the committed manifest lets a member start, hear and cancel only its own presentation searches", () => {
    const parsed = committedManifest();
    // Every grant of the whole manifest, since a broader one on another route would open these subjects too.
    const granted = [
      ...parsed.routes.flatMap((route) => routeGrants(routeChannels(route, parsed.roles), parsed.roles)),
      ...parsed.buckets.flatMap((bucket) => bucketGrants(bucket, parsed.roles)),
    ];
    // One connection may hold every role of its side, bound to the identities it was admitted with.
    const allows = (
      { side, ...identity }: { side: "panel" | "service" } & Record<string, string>,
      direction: "publish" | "subscribe",
      subject: string,
    ) => {
      const named = subject.split(".");
      return granted
        .filter((grant) => grant.direction === direction && parsed.roles.get(grant.role)!.side === side)
        .some((grant) => {
          const tokens = grantText(grant.tokens)
            .replace(/\{(\w+)\}/gu, (placeholder, name: string) => identity[name] ?? placeholder)
            .split(".");
          return tokens.length === named.length && tokens.every((token, index) => token === "*" || token === named[index]);
        });
    };
    const search = (family: "to" | "from", { realm = "realm", organization = "acme", user = "ada" } = {}) =>
      `service.${family}.${realm}.organization.${organization}.realm.user.${user}.editor.presentation.search.token`;
    const ada = { side: "panel", organization: "acme", user: "ada" } as const;
    const realm = { side: "service", organization: "acme", realm: "realm", service: "realm" } as const;

    expect(allows(ada, "publish", search("to"))).toBe(true);
    expect(allows(ada, "publish", `${search("to")}.cancel`)).toBe(true);
    expect(allows(ada, "subscribe", search("from"))).toBe(true);
    expect(allows(realm, "subscribe", search("to"))).toBe(true);
    expect(allows(realm, "subscribe", `${search("to")}.cancel`)).toBe(true);
    expect(allows(realm, "publish", search("from"))).toBe(true);

    for (const other of [{ user: "grace" }, { organization: "rival" }]) {
      expect(allows(ada, "publish", search("to", other))).toBe(false);
      expect(allows(ada, "publish", `${search("to", other)}.cancel`)).toBe(false);
      expect(allows(ada, "subscribe", search("from", other))).toBe(false);
    }
    // A member neither reads requests nor sends steps, and a realm reaches no other realm.
    expect(allows(ada, "subscribe", search("to"))).toBe(false);
    expect(allows(ada, "publish", search("from"))).toBe(false);
    for (const other of [{ realm: "other" }, { organization: "rival" }]) {
      expect(allows(realm, "subscribe", search("to", other))).toBe(false);
      expect(allows(realm, "publish", search("from", other))).toBe(false);
    }
  });

  test("a realm bucket's writers reach their own realm's keys and only its owner creates it", () => {
    const parsed = parseManifest(
      manifestSource(
        "",
        [],
        `  - name: sessions
    scope: realm
    key: [principal_kind, principal_id, session]
    owner: { role: realm_coordinator }
    writers: [{ role: realm_participant }]
    marker_ttl_seconds: 60
`,
      ),
      "routes.yaml",
    );
    const granted = bucketGrants(parsed.buckets[0]!, parsed.roles).map(
      (grant) => `${grant.role} ${grant.direction} ${grantText(grant.tokens)}`,
    );
    expect(granted.filter((grant) => grant.startsWith("realm_participant "))).not.toContainEqual(
      expect.stringContaining("STREAM.CREATE"),
    );
    expect(granted).toContain("realm_coordinator publish $JS.API.STREAM.CREATE.KV_sessions_{realm}");
    expect(granted).toContain("realm_coordinator publish $JS.API.INFO");
    expect(granted.filter((grant) => grant.startsWith("realm_participant "))).not.toContain(
      "realm_participant publish $JS.API.INFO",
    );
    expect(granted).toContain("realm_participant publish $KV.sessions_{realm}.*.*.*");
    expect(granted).toContain("realm_participant publish $JS.API.DIRECT.GET.KV_sessions_{realm}.$KV.sessions_{realm}.*.*.*");
    expect(granted).toContain(
      "realm_participant publish $JS.API.CONSUMER.CREATE.KV_sessions_{realm}.*.$KV.sessions_{realm}.*.*.*",
    );
    expect(granted.filter((grant) => !grant.endsWith(" $JS.API.INFO")).every((grant) => grant.includes("sessions_{realm}"))).toBe(
      true,
    );
  });

  test("a bucket key bound to its writer is written only under that service and read under every one", () => {
    const parsed = parseManifest(
      manifestSource(
        "",
        [],
        `  - name: mirrors
    scope: realm
    key: [value, "{service}", engine]
    owner: { role: realm_coordinator }
    writers: [{ role: realm_participant }]
    marker_ttl_seconds: 60
`,
      ),
      "routes.yaml",
    );
    const writer = bucketGrants(parsed.buckets[0]!, parsed.roles)
      .filter((grant) => grant.role === "realm_participant")
      .map((grant) => grantText(grant.tokens));
    expect(writer.filter((grant) => grant.startsWith("$KV."))).toEqual(["$KV.mirrors_{realm}.*.{service}.*"]);
    expect(writer).toContain("$JS.API.DIRECT.GET.KV_mirrors_{realm}.$KV.mirrors_{realm}.*.*.*");
    expect(writer).toContain("$JS.API.CONSUMER.CREATE.KV_mirrors_{realm}.*.$KV.mirrors_{realm}.*.*.*");
  });

  test("persistent updates grant named consumer operations instead of a subscription", () => {
    expect(
      grants(
        `  - name: members_watch
    scope: organization_actor
    callers: [{ role: organization_member }]
    server: { component: organization-members }
    flow:
      kind: watch
      method: "organization/v1/member.skir:WatchOrganizationMembers"
      operation: organization.members.watch
      request: user.{user}.organization.{organization}.members.watch
      updates:
        payload: "organization/v1/member.skir:OrganizationMembersChanged"
        address: organization.{organization}.members.changed
        delivery: { kind: persistent, stream: TYPEWRITER_MEMBERSHIP, projection: organization_members_changed }
`,
        ["organization-members"],
      ),
    ).toEqual([
      "organization_member publish cloud.to.user.{user}.organization.{organization}.members.watch",
      "organization_member publish $JS.API.STREAM.INFO.TYPEWRITER_MEMBERSHIP",
      "organization_member publish $JS.API.CONSUMER.CREATE.TYPEWRITER_MEMBERSHIP.{consumer:organization_members_changed}.cloud.from.organization.{organization}.members.changed",
      "organization_member publish $JS.API.CONSUMER.INFO.TYPEWRITER_MEMBERSHIP.{consumer:organization_members_changed}",
      "organization_member publish $JS.API.CONSUMER.MSG.NEXT.TYPEWRITER_MEMBERSHIP.{consumer:organization_members_changed}",
      "organization_member publish $JS.API.CONSUMER.DELETE.TYPEWRITER_MEMBERSHIP.{consumer:organization_members_changed}",
    ]);
  });

  test("a realm service route grants a participant its own requests and the coordinator every service's", () => {
    expect(
      grants(
        `  - name: service_commit
    scope: realm_service
    callers: [{ role: realm_participant }]
    server: { role: realm_coordinator }
    flow:
      kind: unary
      method: "editor/v1/authoring.skir:CommitPreparedEdit"
      operation: commit
      request: commit.service.{service}
`,
      ),
    ).toEqual(
      expect.arrayContaining([
        "realm_participant publish service.to.{realm}.organization.{organization}.realm.commit.service.{service}",
        "realm_coordinator subscribe service.to.{realm}.organization.{organization}.realm.commit.service.*",
      ]),
    );
  });

  test("a server hears every caller of its tenant, also when it calls the same route under its own name", () => {
    const route = (caller: string, server: string) => `  - name: service_call
    scope: realm_service
    callers: [{ role: ${caller} }]
    server: { role: ${server} }
    flow:
      kind: unary
      method: "editor/v1/authoring.skir:CommitPreparedEdit"
      operation: call
      request: call.service.{service}
`;
    const granted = (caller: string, server: string) => grants(route(caller, server));
    const tenant = "{realm}.organization.{organization}.realm.call.service";

    expect(granted("realm_participant", "realm_participant")).toEqual([
      `realm_participant publish service.to.${tenant}.{service}`,
      `realm_participant subscribe service.to.${tenant}.*`,
    ]);
    expect(granted("realm_participant", "realm_coordinator")).toEqual([
      `realm_participant publish service.to.${tenant}.{service}`,
      `realm_coordinator subscribe service.to.${tenant}.*`,
    ]);
    expect(granted("realm_coordinator", "realm_participant")).toEqual([
      `realm_coordinator publish service.from.${tenant}.{service}`,
      `realm_participant subscribe service.from.${tenant}.*`,
    ]);
  });

  test("a service hears only its own requests when the caller names the service it calls", () => {
    expect(
      grants(
        `  - name: service_ask
    scope: service
    callers: [{ component: service-registration }]
    server: { role: registered_service }
    flow:
      kind: unary
      method: "service/v1/status.skir:QueryServiceBinding"
      operation: service.ask
      request: service.{service}.ask
`,
        ["service-registration"],
      ),
    ).toEqual(["registered_service subscribe cloud.from.service.{service}.ask"]);
  });

  test("a persistent watch for a role without a personal identifier is refused", () => {
    const parsed = manifest(
      `  - name: realm_watch
    scope: realm
    callers: [{ role: realm_coordinator }]
    server: { role: realm_participant }
    flow:
      kind: watch
      method: "editor/v1/catalog.skir:WatchEditorCatalog"
      operation: realm.watch
      request: realm.watch
      updates:
        payload: "editor/v1/catalog.skir:CatalogInvalidated"
        address: realm.changed
        delivery: { kind: persistent, stream: TYPEWRITER_REALM, projection: realm_changed }
`,
      [],
    );
    const roles = new Map(parsed.roles);
    roles.set("realm_coordinator", { ...role("realm_coordinator"), personal: undefined });
    expect(() => routeGrants(routeChannels(parsed.routes[0]!, roles), roles)).toThrow(
      "persistent consumers of role realm_coordinator need a personal identifier",
    );
  });
});

function permissionsFor(...names: string[]): string[] {
  const parsed = committedManifest();
  return parsed.routes
    .filter((route) => names.includes(route.name))
    .flatMap((route) =>
      routeGrants(routeChannels(route, parsed.roles), parsed.roles).map(
        (grant) => `${grant.role} ${grant.direction} ${grantText(grant.tokens)}`,
      ),
    );
}

test("a service writes and follows stored data as nobody but itself, and only the coordinator publishes changed batches", () => {
  const permissions = permissionsFor("stored_commit", "stored_follow", "stored_purge", "engine_changed");
  const realm = "{realm}.organization.{organization}.realm";
  expect(permissions.sort()).toEqual(
    [
      ...["commit", "follow", "purge"].flatMap((operation) => [
        `realm_participant publish service.to.${realm}.stored.${operation}.service.{service}`,
        `realm_coordinator subscribe service.to.${realm}.stored.${operation}.service.*`,
      ]),
      `realm_coordinator publish service.from.${realm}.engine.*.changed`,
      `realm_participant subscribe service.from.${realm}.engine.*.changed`,
    ].sort(),
  );
});

test("a service sends events as nobody but itself, only the realm's host sends actions, and a member emits as nobody but itself", () => {
  const permissions = permissionsFor("engine_event", "engine_action", "event_emit");
  expect(permissions).toEqual([
    "realm_participant publish service.to.{realm}.organization.{organization}.realm.engine.*.event.service.{service}",
    "realm_participant subscribe service.to.{realm}.organization.{organization}.realm.engine.*.event.service.*",
    "realm_coordinator publish service.from.{realm}.organization.{organization}.realm.engine.*.action",
    "realm_participant subscribe service.from.{realm}.organization.{organization}.realm.engine.*.action",
    "organization_member publish service.to.*.organization.{organization}.realm.event.emit.user.{user}",
    "realm_participant subscribe service.to.{realm}.organization.{organization}.realm.event.emit.user.*",
  ]);
});

test("only the realm's host submits what a server gave for a field, as itself, and only the realm hears it", () => {
  const route = "service.from.{realm}.organization.{organization}.realm.editor.authoring.field.commit.service";
  expect(permissionsFor("authoring_field_commit")).toEqual([
    `realm_coordinator publish ${route}.{service}`,
    `realm_coordinator subscribe ${route}.*`,
  ]);
});

test("only the coordinator asks an engine for evidence, under its own service, and every engine hears it", () => {
  const permissions = permissionsFor("evidence_read", "engine_evidence");
  const realm = "{realm}.organization.{organization}.realm";
  expect(permissions).toEqual([
    "organization_member publish service.to.*.organization.{organization}.realm.evidence.read.user.{user}",
    `realm_participant subscribe service.to.${realm}.evidence.read.user.*`,
    `realm_coordinator publish service.from.${realm}.engine.*.evidence.service.{service}`,
    `realm_participant subscribe service.from.${realm}.engine.*.evidence.service.*`,
  ]);
});

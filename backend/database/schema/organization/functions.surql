-- Shared membership policy for schema guards and organization command handlers.
-- Mutation functions run inside the caller's transaction and return projection values with
-- their new sequences. Rust handlers publish those facts separately after the transaction commits.
DEFINE FUNCTION OVERWRITE fn::organization::roles::valid_for(
    $roles: array<record<organization_role>>,
    $organization: record<organization>
) -> bool {
    RETURN array::len($roles) > 0 AND $roles.all(|$role| $role.organization = $organization);
};

DEFINE FUNCTION OVERWRITE fn::organization::roles::assignable_for(
    $roles: array<record<organization_role>>,
    $organization: record<organization>
) -> bool {
    RETURN $roles.all(|$role| $role.organization = $organization AND $role.assignable = true);
};

DEFINE FUNCTION OVERWRITE fn::organization::roles::has_named_role(
    $roles: array<record<organization_role>>,
    $name: string
) -> bool {
    RETURN $roles.any(|$role| $role.name = $name);
};

DEFINE FUNCTION OVERWRITE fn::organization::member(
    $account: option<record<user>>,
    $organization: option<record<organization>>
) -> bool {
    IF $account == NONE OR $organization == NONE {
        RETURN false
    };

    RETURN (SELECT VALUE id FROM member_of WHERE in = $account AND out = $organization LIMIT 1) != [];
};

DEFINE FUNCTION OVERWRITE fn::organization::founder_member(
    $account: option<record<user>>,
    $organization: option<record<organization>>
) -> bool {
    IF $account == NONE OR $organization == NONE {
        RETURN false
    };

    LET $role_sets = (SELECT VALUE roles FROM member_of WHERE out = $organization AND in = $account);
    LET $roles = array::flatten($role_sets);

    RETURN fn::organization::roles::has_named_role($roles, "founder");
};

DEFINE FUNCTION OVERWRITE fn::account::organization::unit(
    $account: record<user>,
    $organization: record<organization>
) -> option<record> {
    RETURN NONE;
};

DEFINE FUNCTION OVERWRITE fn::account::organization::teams(
    $account: record<user>,
    $organization: record<organization>
) -> array<any> {
    RETURN [];
};

-- Replaces assignable roles for the whole selection while retaining each member's protected roles.
-- Default roles are used only when the combined selection would otherwise be empty. All targets
-- and the remaining founder role holders are checked before any membership is changed.
DEFINE FUNCTION OVERWRITE fn::organization::members::update_roles(
    $org: record<organization>,
    $users: array<record<user>>,
    $roles: array<record<organization_role>>
) {
    IF array::is_empty($users) OR array::len(array::distinct($users)) != array::len($users) {
        RETURN {
            outcome: 'invalid-selection-error'
        }
    };

    LET $members = SELECT *
        FROM member_of
        WHERE in IN $users AND out = $org;
    LET $missing_users = array::complement($users, $members.in);

    IF array::len($missing_users) > 0 {
        RETURN {
            outcome: 'user-not-found-error',
            user_ids: $missing_users
        }
    };

    LET $requested = SELECT *
        FROM $roles
        WHERE organization = $org;
    LET $missing = array::complement(array::distinct($roles), $requested.id);

    IF array::len($missing) > 0 {
        RETURN {
            outcome: 'roles-not-found-error',
            role_ids: $missing
        }
    };

    LET $defaults = SELECT VALUE id
        FROM organization_role
        WHERE organization = $org AND default_role;

    LET $changes = $members.map(|$member| {
        LET $protected = SELECT VALUE id
            FROM $member.roles
            WHERE !assignable;
        LET $effective = array::distinct(array::union($roles, $protected));

        RETURN {
            id: $member.id,
            user_id: $member.in,
            roles: IF array::is_empty($effective) { $defaults } ELSE { $effective },
            forbidden: (SELECT VALUE id FROM $requested WHERE !assignable AND id NOT IN $protected)
        };
    });

    LET $forbidden = $changes.filter(|$change| array::len($change.forbidden) > 0);

    IF array::len($forbidden) > 0 {
        RETURN {
            outcome: 'roles-not-assignable-error',
            user_ids: $forbidden.user_id,
            role_ids: array::distinct(array::flatten($forbidden.forbidden))
        }
    };

    LET $empty = $changes.filter(|$change| array::is_empty($change.roles));

    IF array::len($empty) > 0 {
        RETURN {
            outcome: 'roles-required-error',
            user_ids: $empty.user_id
        }
    };

    LET $remaining_founders = SELECT VALUE id
        FROM member_of
        WHERE out = $org
            AND in NOT IN $users
            AND fn::organization::roles::has_named_role(roles, 'founder');

    IF array::is_empty($remaining_founders)
        AND !array::any(
            $changes,
            |$change| fn::organization::roles::has_named_role($change.roles, 'founder')
        )
    {
        RETURN {
            outcome: 'founder-role-required-error'
        }
    };

    FOR $change IN $changes {
        UPDATE ONLY $change.id SET roles = $change.roles;
    };

    LET $sequence = UPDATE ONLY $org SET members_sequence += 1
        RETURN VALUE members_sequence;

    LET $result = {
        outcome: 'updated',
        members: (
            SELECT
                in.id AS user_id,
                in.name AS name,
                in.email AS email,
                in.avatar_url AS avatar_url,
                roles.* AS roles,
                joined_at
            FROM member_of
            WHERE in IN $users AND out = $org
            FETCH roles
        ),
        sequence: $sequence
    };

    RETURN $result;
} PERMISSIONS NONE;

DEFINE FUNCTION OVERWRITE fn::organization::members::approve_requests(
    $org: record<organization>,
    $requests: array<record<request_to_join>>,
    $roles: array<record<organization_role>>
) {
    IF array::is_empty($requests) OR array::len(array::distinct($requests)) != array::len($requests) {
        RETURN {
            outcome: 'invalid-selection-error'
        }
    };

    LET $pending = SELECT
            id,
            in.* AS user,
            out.* AS organization,
            requested_at,
            expires_at
        FROM $requests
        WHERE out = $org AND expires_at > time::now();
    LET $missing_requests = array::complement($requests, $pending.id);

    IF array::len($missing_requests) > 0 {
        RETURN {
            outcome: 'request-not-found-error',
            request_ids: $missing_requests
        }
    };

    IF array::len(array::distinct($pending.user.id)) != array::len($pending) {
        RETURN {
            outcome: 'invalid-selection-error'
        }
    };

    IF array::is_empty($roles) {
        RETURN {
            outcome: 'roles-required-error'
        }
    };

    LET $requested = SELECT *
        FROM $roles
        WHERE organization = $org;
    LET $missing = array::complement(array::distinct($roles), $requested.id);

    IF array::len($missing) > 0 {
        RETURN {
            outcome: 'roles-not-found-error',
            role_ids: $missing
        }
    };

    LET $unassignable = SELECT VALUE id
        FROM $requested
        WHERE !assignable;

    IF array::len($unassignable) > 0 {
        RETURN {
            outcome: 'roles-not-assignable-error',
            role_ids: $unassignable
        }
    };

    LET $existing = SELECT VALUE in
        FROM member_of
        WHERE in IN $pending.user.id AND out = $org;

    IF array::len($existing) > 0 {
        RETURN {
            outcome: 'user-already-member-error',
            user_ids: $existing
        }
    };

    FOR $pending_request IN $pending {
        LET $user = $pending_request.user.id;
        RELATE $user->member_of->$org SET roles = $roles;
        DELETE $pending_request.id;
        UPDATE ONLY $user SET
            organizations_sequence += 1,
            join_requests_sequence += 1;
    };

    LET $join_requests_sequence = UPDATE ONLY $org SET join_requests_sequence += 1
        RETURN VALUE join_requests_sequence;
    LET $members_sequence = UPDATE ONLY $org SET members_sequence += 1
        RETURN VALUE members_sequence;

    LET $result = {
        outcome: 'approved',
        approvals: $pending.map(|$pending_request| {
            RETURN {
                request: $pending_request,
                member: (
                    SELECT
                        in.id AS user_id,
                        in.name AS name,
                        in.email AS email,
                        in.avatar_url AS avatar_url,
                        roles.* AS roles,
                        joined_at
                    FROM member_of
                    WHERE in = $pending_request.user.id AND out = $org
                    FETCH roles
                )[0],
                user_join_requests_sequence: (SELECT VALUE join_requests_sequence FROM ONLY $pending_request.user.id),
                user_organizations_sequence: (SELECT VALUE organizations_sequence FROM ONLY $pending_request.user.id)
            };
        }),
        join_requests_sequence: $join_requests_sequence,
        members_sequence: $members_sequence
    };

    RETURN $result;
} PERMISSIONS NONE;

-- Records one use of $code, as `organization_join_code.uses` defines it. A single use code is
-- deleted by it, and then `code` is NONE.
DEFINE FUNCTION OVERWRITE fn::organization::join_codes::record_use(
    $code: record<organization_join_code>
) {
    LET $organization = $code.organization;
    LET $used = IF $code.single_use {
        DELETE $code;
        NONE
    } ELSE {
        UPDATE ONLY $code SET uses += 1
            RETURN id, created_at, expires_at, single_use, auto_accept_roles, created_by, uses
    };
    LET $sequence = UPDATE ONLY $organization SET join_codes_sequence += 1
        RETURN VALUE join_codes_sequence;

    RETURN {
        code: $used,
        sequence: $sequence
    };
} PERMISSIONS NONE;

-- Only the founder may change, transfer or delete an organization. Nobody is the founder of one
-- that does not exist.
DEFINE FUNCTION OVERWRITE fn::organization::require_founder(
    $org: record<organization>,
    $actor: record<user>
) {
    IF $org.founder != $actor {
        THROW 'not-founder-error'
    };
} PERMISSIONS NONE;

-- Advances the organization list of every member of $org. Returns each user with the sequence of
-- the change that their list must be told.
DEFINE FUNCTION OVERWRITE fn::organization::lists_changed(
    $org: record<organization>
) -> array<object> {
    LET $users = SELECT VALUE in FROM member_of WHERE out = $org;
    RETURN $users.map(|$user| {
        LET $sequence = UPDATE ONLY $user SET organizations_sequence += 1
            RETURN VALUE organizations_sequence;
        RETURN { user: $user, sequence: $sequence };
    });
} PERMISSIONS NONE;

-- Changes the name and the logo under the organization's revision. A stale request whose values
-- are already stored, as when its first send landed, returns the stored organization with the
-- list of the actor as it is and writes nothing.
DEFINE FUNCTION OVERWRITE fn::organization::update(
    $org: record<organization>,
    $actor: record<user>,
    $expected_revision: int,
    $name: string,
    $logo_url: option<string>
) {
    fn::organization::require_founder($org, $actor);

    LET $current = SELECT * FROM ONLY $org;
    IF $current.revision != $expected_revision {
        IF $current.name = $name AND $current.logo_url = $logo_url {
            RETURN {
                outcome: 'updated',
                organization: $current,
                lists: [{ user: $actor, sequence: $actor.organizations_sequence }]
            }
        };
        RETURN { outcome: 'conflict-error', actual: $current }
    };

    IF !fn::is_id($name) {
        THROW 'name-invalid-error'
    };
    IF $logo_url != NONE AND !fn::is_http_url($logo_url) {
        THROW 'logo-url-invalid-error'
    };
    -- Its files are being deleted.
    IF $logo_url != $current.logo_url AND (SELECT VALUE id FROM organization_picture
        WHERE address = $logo_url AND leaving_at != NONE) != [] {
        THROW 'logo-url-invalid-error'
    };
    IF (SELECT VALUE id FROM organization WHERE name = $name AND id != $org) != [] {
        THROW 'name-taken-error'
    };

    LET $updated = UPDATE ONLY $org SET
        name = $name,
        logo_url = $logo_url,
        revision += 1
        RETURN AFTER;
    LET $result = {
        outcome: 'updated',
        organization: $updated,
        lists: fn::organization::lists_changed($org)
    };
    RETURN $result;
} PERMISSIONS NONE;

-- Makes $next the founder. They gain the founder role first, so the organization never is without
-- a holder. The founder before loses it, and gets the default roles when no other role is left.
DEFINE FUNCTION OVERWRITE fn::organization::transfer(
    $org: record<organization>,
    $actor: record<user>,
    $next: record<user>
) {
    fn::organization::require_founder($org, $actor);
    IF $next = $actor {
        THROW 'already-founder-error'
    };
    IF !fn::organization::member($next, $org) {
        THROW 'user-not-member-error'
    };

    LET $founder_role = (SELECT VALUE id FROM organization_role
        WHERE organization = $org AND name = 'founder')[0];
    LET $defaults = SELECT VALUE id
        FROM organization_role
        WHERE organization = $org AND default_role;
    LET $kept = (SELECT VALUE roles FROM member_of WHERE in = $actor AND out = $org)[0]
        .filter(|$role| $role != $founder_role);

    UPDATE member_of SET roles = array::distinct(array::concat([$founder_role], roles))
        WHERE in = $next AND out = $org;
    UPDATE member_of SET roles = IF array::is_empty($kept) { $defaults } ELSE { $kept }
        WHERE in = $actor AND out = $org;
    LET $updated = UPDATE ONLY $org SET
        founder = $next,
        revision += 1,
        members_sequence += 1
        RETURN AFTER;

    LET $result = {
        organization: $updated,
        lists: fn::organization::lists_changed($org),
        members: (
            SELECT
                in.id AS user_id,
                in.name AS name,
                in.email AS email,
                in.avatar_url AS avatar_url,
                roles.* AS roles,
                joined_at
            FROM member_of
            WHERE in IN [$actor, $next] AND out = $org
            FETCH roles
        ),
        members_sequence: $updated.members_sequence
    };
    RETURN $result;
} PERMISSIONS NONE;

-- Deletes the organization with everything that only exists in it. Its services stay, unbound.
-- Returns the lists of the members, and the requests that nobody can answer anymore.
DEFINE FUNCTION OVERWRITE fn::organization::delete(
    $org: record<organization>,
    $actor: record<user>
) {
    fn::organization::require_founder($org, $actor);

    LET $lists = fn::organization::lists_changed($org);
    LET $waiting = SELECT id, in AS user FROM request_to_join WHERE out = $org;
    LET $requests = $waiting.map(|$request| {
        LET $sequence = UPDATE ONLY $request.user SET join_requests_sequence += 1
            RETURN VALUE join_requests_sequence;
        RETURN { user: $request.user, request: $request.id, sequence: $sequence };
    });

    LET $services = SELECT VALUE id FROM service WHERE organization = $org;
    DELETE ONLY $org RETURN BEFORE;
    FOR $service IN $services {
        fn::service::service_engine_changed($service);
    };

    RETURN { lists: $lists, requests: $requests };
} PERMISSIONS NONE;

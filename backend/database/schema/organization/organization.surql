-- Creating an organization also creates its initial roles and founder membership through the
-- setup event below. Projection sequences are advanced by the commands that publish their changes.
DEFINE TABLE OVERWRITE organization SCHEMAFULL
    PERMISSIONS NONE;

DEFINE FIELD OVERWRITE name ON organization TYPE string
    ASSERT fn::is_id($value);

DEFINE FIELD OVERWRITE logo_url ON organization TYPE option<string>
    ASSERT $value == NONE OR fn::is_http_url($value);

DEFINE FIELD OVERWRITE founder ON organization TYPE record<user>
    REFERENCE ON DELETE REJECT
    DEFAULT $auth;

-- Grows with every change of the organization itself, so a change based on an older one is noticed.
DEFINE FIELD OVERWRITE revision ON organization TYPE int
    DEFAULT 1
    ASSERT $value >= 1;

DEFINE FIELD OVERWRITE members_sequence ON organization TYPE int
    DEFAULT 0
    ASSERT $value >= 0;

DEFINE FIELD OVERWRITE join_requests_sequence ON organization TYPE int
    DEFAULT 0
    ASSERT $value >= 0;

DEFINE FIELD OVERWRITE join_codes_sequence ON organization TYPE int
    DEFAULT 0
    ASSERT $value >= 0;

DEFINE FIELD OVERWRITE created_at ON organization TYPE datetime
    DEFAULT time::now()
    READONLY
    VALUE $before OR time::now();

DEFINE FIELD OVERWRITE updated_at ON organization TYPE datetime
    DEFAULT time::now()
    VALUE time::now();

DEFINE INDEX OVERWRITE organization_name_unique ON organization FIELDS name UNIQUE;
DEFINE INDEX OVERWRITE organization_logo_url ON organization FIELDS logo_url;

-- Keeps the stored pictures told whether an organization uses them, in the transaction that changes it.
DEFINE EVENT OVERWRITE follow_picture ON organization WHEN $before.logo_url != $after.logo_url THEN {
    fn::organization::picture::follow([$before.logo_url, $after.logo_url]);
};

DEFINE EVENT OVERWRITE setup_organization ON organization WHEN $event = "CREATE" THEN {
    LET $founder_role = CREATE ONLY organization_role SET
        name = "founder",
        organization = $after.id,
        color = fn::color("#53AAD0"),
        deletable = false,
        assignable = false,
        default_role = false,
        priority = 9223372036854775807;

    LET $writer_role = CREATE ONLY organization_role SET
        name = "writer",
        organization = $after.id,
        color = $gray,
        deletable = false,
        assignable = true,
        default_role = true,
        priority = 0;

    LET $founder = $after.founder;
    LET $organization = $after.id;
    RELATE $founder->member_of->$organization SET
        roles = [$founder_role.id];
};

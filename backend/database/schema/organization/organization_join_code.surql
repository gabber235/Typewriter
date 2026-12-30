DEFINE TABLE OVERWRITE organization_join_code SCHEMAFULL
    PERMISSIONS NONE;

DEFINE FIELD OVERWRITE organization ON organization_join_code TYPE record<organization>
    REFERENCE ON DELETE CASCADE;

DEFINE FIELD OVERWRITE created_at ON organization_join_code TYPE datetime
    DEFAULT time::now()
    READONLY
    VALUE $before OR time::now();

-- Not READONLY, since that would refuse to unset it, and with it the deletion of the account.
DEFINE FIELD OVERWRITE created_by ON organization_join_code TYPE option<record<user>>
    REFERENCE ON DELETE UNSET
    DEFAULT $auth;

DEFINE FIELD OVERWRITE expires_at ON organization_join_code TYPE none | null | datetime
    DEFAULT time::now() + 7d;

DEFINE FIELD OVERWRITE single_use ON organization_join_code TYPE bool
    DEFAULT true;

-- How often the code brought someone to the organization: a person became a member by it, or a
-- request to join was recorded by it. The transaction that records either adds the use, so an
-- attempt that is refused never counts, nor does asking again while the request is still open.
-- Someone who asks anew after their request was declined or withdrawn counts again, and deciding on
-- a request changes nothing. A single use code is deleted by its first use, so it always reads 0.
DEFINE FIELD OVERWRITE uses ON organization_join_code TYPE int
    DEFAULT 0
    ASSERT $value >= 0;

DEFINE FIELD OVERWRITE auto_accept_roles ON organization_join_code TYPE array<record<organization_role>>
    DEFAULT []
    ASSERT {
        IF !fn::organization::roles::assignable_for($value, $this.organization) {
            THROW "Auto-accept roles must be assignable roles from the target organization"
        };
        RETURN true;
    };

DEFINE INDEX OVERWRITE organization_join_code_by_organization ON organization_join_code FIELDS organization;
DEFINE INDEX OVERWRITE organization_join_code_by_expiry ON organization_join_code FIELDS expires_at;

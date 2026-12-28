-- Every picture in the bucket has a record here, made before the picture is written and removed after it is
-- deleted, so nothing in the bucket is ever forgotten. The key is the hash of what was written, so the same
-- picture is stored once whoever uploads it.
DEFINE TABLE OVERWRITE organization_picture SCHEMAFULL
    PERMISSIONS NONE;

-- What an organization has as its logo_url when it uses the picture.
DEFINE FIELD OVERWRITE address ON organization_picture TYPE string
    ASSERT fn::is_http_url($value);

DEFINE FIELD OVERWRITE uploaded_by ON organization_picture TYPE record<user>;

DEFINE FIELD OVERWRITE uploaded_at ON organization_picture TYPE datetime
    DEFAULT time::now()
    READONLY
    VALUE $before OR time::now();

-- Whether an organization uses it, and since when that is so. Only fn::organization::picture::follow changes these.
DEFINE FIELD OVERWRITE used ON organization_picture TYPE bool
    DEFAULT false;

DEFINE FIELD OVERWRITE touched_at ON organization_picture TYPE datetime
    DEFAULT time::now();

-- Set while the files are being deleted. Nobody can take the picture then.
DEFINE FIELD OVERWRITE leaving_at ON organization_picture TYPE option<datetime>;

DEFINE INDEX OVERWRITE organization_picture_address_unique ON organization_picture FIELDS address UNIQUE;
DEFINE INDEX OVERWRITE organization_picture_uploads ON organization_picture FIELDS uploaded_by, uploaded_at;
DEFINE INDEX OVERWRITE organization_picture_unused ON organization_picture FIELDS used, touched_at;

-- Writes whether the pictures at $addresses are used. An organization that takes a picture and a sweep that lets
-- it go write the same record, so only one of them commits.
DEFINE FUNCTION OVERWRITE fn::organization::picture::follow($addresses: array) {
    FOR $picture IN (SELECT id, address, leaving_at FROM organization_picture WHERE address IN $addresses) {
        LET $used = array::len(SELECT VALUE id FROM organization WHERE logo_url = $picture.address LIMIT 1) > 0;
        IF $used AND $picture.leaving_at != NONE {
            THROW 'logo-url-invalid-error'
        };
        UPDATE $picture.id SET used = $used, touched_at = time::now();
    };
} PERMISSIONS NONE;

-- Makes room for a picture $user uploads, before it is written. A person adds at most 20 new pictures a day.
DEFINE FUNCTION OVERWRITE fn::organization::picture::claim(
    $picture: record<organization_picture>,
    $user: record<user>,
    $address: string
) {
    LET $known = SELECT * FROM ONLY $picture;
    IF $known != NONE {
        -- Its files may be deleted at this moment. One that still leaves after a minute was given up on.
        IF $known.leaving_at != NONE AND $known.leaving_at > time::now() - 1m {
            THROW 'picture-leaving'
        };
        UPDATE $picture SET address = $address, touched_at = time::now(), leaving_at = NONE;
        RETURN true
    };

    LET $today = array::len(SELECT VALUE id FROM organization_picture
        WHERE uploaded_by = $user AND uploaded_at > time::now() - 1d);
    IF $today >= 20 {
        THROW 'picture-limit-error'
    };
    CREATE $picture SET address = $address, uploaded_by = $user;
    RETURN true
} PERMISSIONS NONE;

-- Lets go of a few pictures no organization used for a week. Their files are deleted next, then the records.
DEFINE FUNCTION OVERWRITE fn::organization::picture::sweep() {
    LET $unused = SELECT VALUE id FROM organization_picture
        WHERE used = false
            AND touched_at < time::now() - 1w
            AND (leaving_at = NONE OR leaving_at < time::now() - 1m)
        LIMIT 10;
    RETURN UPDATE $unused SET leaving_at = time::now() RETURN VALUE id
} PERMISSIONS NONE;

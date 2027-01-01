-- The parts of text that is too long for its row. A list of rows is read a thousand at a time, whatever limit was asked, and
-- no answer of TiKV may be over 4 MB. Parts are never changed, and go once no row names them.
DEFINE TABLE OVERWRITE stored_text SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE text ON stored_text TYPE string;
DEFINE EVENT OVERWRITE stored_value_value ON stored_value WHEN $before.value != $after.value AND type::is_array($before.value) THEN {
    DELETE $before.value;
};
DEFINE EVENT OVERWRITE stored_value_mentioned ON stored_value WHEN $before.mentioned != $after.mentioned AND type::is_array($before.mentioned) THEN {
    DELETE $before.mentioned;
};
DEFINE EVENT OVERWRITE stored_invalidation_changes ON stored_invalidation WHEN $before.changes != $after.changes AND type::is_array($before.changes) THEN {
    DELETE $before.changes;
};
DEFINE EVENT OVERWRITE stored_invalidation_subscribers ON stored_invalidation WHEN $before.subscribers != $after.subscribers AND type::is_array($before.subscribers) THEN {
    DELETE $before.subscribers;
};
DEFINE EVENT OVERWRITE stored_invalidation_lifetimes ON stored_invalidation WHEN $before.lifetimes != $after.lifetimes AND type::is_array($before.lifetimes) THEN {
    DELETE $before.lifetimes;
};
DEFINE EVENT OVERWRITE stored_work_before ON stored_work WHEN $before.before != $after.before AND type::is_array($before.before) THEN {
    DELETE $before.before;
};
DEFINE EVENT OVERWRITE stored_work_after ON stored_work WHEN $before.after != $after.after AND type::is_array($before.after) THEN {
    DELETE $before.after;
};
DEFINE EVENT OVERWRITE stored_dependency_evidence ON stored_dependency WHEN $before.evidence != $after.evidence AND type::is_array($before.evidence) THEN {
    DELETE $before.evidence;
};

DEFINE TABLE OVERWRITE stored_value SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE address ON stored_value TYPE string;
DEFINE FIELD OVERWRITE declaration ON stored_value TYPE string;
DEFINE FIELD OVERWRITE path ON stored_value TYPE string;
DEFINE FIELD OVERWRITE owners ON stored_value TYPE array<string>;
DEFINE FIELD OVERWRITE bindings ON stored_value TYPE array<string>;
DEFINE FIELD OVERWRITE value ON stored_value TYPE string | array<record<stored_text>>;
-- What finds this row when something its value points to ends, and what of the value goes then.
DEFINE FIELD OVERWRITE mentions ON stored_value TYPE array<string>;
DEFINE FIELD OVERWRITE mentioned ON stored_value TYPE string | array<record<stored_text>>;
-- The number of the change that wrote it.
DEFINE FIELD OVERWRITE at ON stored_value TYPE int;
-- An index over a list is used only when it names each item of it.
DEFINE INDEX OVERWRITE stored_mentions ON stored_value FIELDS mentions.*;
DEFINE INDEX OVERWRITE stored_declaration ON stored_value FIELDS declaration;
DEFINE INDEX OVERWRITE stored_owners ON stored_value FIELDS owners.*;
DEFINE INDEX OVERWRITE stored_bindings ON stored_value FIELDS declaration, bindings.*;
DEFINE INDEX OVERWRITE stored_value_order ON stored_value FIELDS declaration, address;

DEFINE TABLE OVERWRITE stored_ended SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE mention ON stored_ended TYPE string;
DEFINE FIELD OVERWRITE at ON stored_ended TYPE int;

DEFINE TABLE OVERWRITE stored_owner SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE since ON stored_owner TYPE int;
DEFINE FIELD OVERWRITE lifetime ON stored_owner TYPE string;
DEFINE FIELD OVERWRITE parents ON stored_owner TYPE array<string>;
DEFINE INDEX OVERWRITE stored_parents ON stored_owner FIELDS parents.*;

DEFINE TABLE OVERWRITE stored_state SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE value ON stored_state TYPE option<string>;
DEFINE FIELD OVERWRITE number ON stored_state TYPE option<int>;

DEFINE TABLE OVERWRITE stored_decision SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE reason ON stored_decision TYPE option<string>;
-- What the changes gave whoever made them, for when the same write is sent again.
DEFINE FIELD OVERWRITE kept ON stored_decision TYPE option<string>;

DEFINE TABLE OVERWRITE stored_progress SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE prefix ON stored_progress TYPE int;

DEFINE TABLE OVERWRITE stored_invalidation SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE sources ON stored_invalidation TYPE array<string>;
DEFINE INDEX OVERWRITE stored_invalidation_sources ON stored_invalidation FIELDS sources.*;
DEFINE FIELD OVERWRITE sequence ON stored_invalidation TYPE int;
DEFINE FIELD OVERWRITE changes ON stored_invalidation TYPE string | array<record<stored_text>>;
DEFINE FIELD OVERWRITE population ON stored_invalidation TYPE array<string>;
DEFINE FIELD OVERWRITE lifetimes ON stored_invalidation TYPE string | array<record<stored_text>>;
DEFINE FIELD OVERWRITE cursor ON stored_invalidation TYPE option<string>;
DEFINE FIELD OVERWRITE providers ON stored_invalidation TYPE array<string>;
DEFINE FIELD OVERWRITE subscribers ON stored_invalidation TYPE string | array<record<stored_text>>;
DEFINE FIELD OVERWRITE led ON stored_invalidation TYPE string;
DEFINE INDEX OVERWRITE stored_invalidation_order ON stored_invalidation FIELDS sequence;

DEFINE TABLE OVERWRITE stored_work SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE key ON stored_work TYPE string;
DEFINE FIELD OVERWRITE token ON stored_work TYPE string;
DEFINE FIELD OVERWRITE owners ON stored_work TYPE string;
DEFINE FIELD OVERWRITE owner_keys ON stored_work TYPE array<string>;
DEFINE FIELD OVERWRITE earliest ON stored_work TYPE int;
DEFINE FIELD OVERWRITE carried ON stored_work TYPE option<int>;
DEFINE INDEX OVERWRITE stored_work_carried ON stored_work FIELDS carried;
DEFINE FIELD OVERWRITE before ON stored_work TYPE string | array<record<stored_text>>;
DEFINE FIELD OVERWRITE after ON stored_work TYPE string | array<record<stored_text>>;
DEFINE FIELD OVERWRITE deadline ON stored_work TYPE option<string>;
DEFINE FIELD OVERWRITE subscription ON stored_work TYPE option<string>;
DEFINE FIELD OVERWRITE led ON stored_work TYPE string;
DEFINE FIELD OVERWRITE priority ON stored_work TYPE int DEFAULT 0;
DEFINE FIELD OVERWRITE turn ON stored_work TYPE int DEFAULT 0;
DEFINE INDEX OVERWRITE stored_work_order ON stored_work FIELDS earliest, key;
DEFINE INDEX OVERWRITE stored_work_priority ON stored_work FIELDS priority, turn, earliest, key;
DEFINE INDEX OVERWRITE stored_work_subscription ON stored_work FIELDS subscription;
DEFINE INDEX OVERWRITE stored_work_owners ON stored_work FIELDS owner_keys.*;

DEFINE TABLE OVERWRITE stored_refusal SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE key ON stored_refusal TYPE string;
DEFINE FIELD OVERWRITE owner_keys ON stored_refusal TYPE array<string>;
DEFINE FIELD OVERWRITE reason ON stored_refusal TYPE string;
DEFINE FIELD OVERWRITE at ON stored_refusal TYPE int;
DEFINE FIELD OVERWRITE number ON stored_refusal TYPE int;
DEFINE INDEX OVERWRITE stored_refusal_order ON stored_refusal FIELDS number;
DEFINE INDEX OVERWRITE stored_refusal_owners ON stored_refusal FIELDS owner_keys.*;

DEFINE TABLE OVERWRITE stored_dependency SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE key ON stored_dependency TYPE string;
DEFINE FIELD OVERWRITE owners ON stored_dependency TYPE string;
DEFINE FIELD OVERWRITE owner_keys ON stored_dependency TYPE array<string>;
DEFINE FIELD OVERWRITE exact ON stored_dependency TYPE array<string>;
DEFINE FIELD OVERWRITE queries ON stored_dependency TYPE array<string>;
DEFINE FIELD OVERWRITE declarations ON stored_dependency TYPE array<string>;
DEFINE FIELD OVERWRITE publication ON stored_dependency TYPE string;
DEFINE FIELD OVERWRITE executable ON stored_dependency TYPE option<string>;
DEFINE FIELD OVERWRITE evidence ON stored_dependency TYPE string | array<record<stored_text>>;
DEFINE FIELD OVERWRITE absent_owners ON stored_dependency TYPE array<string>;
DEFINE FIELD OVERWRITE observed_owner_keys ON stored_dependency TYPE array<string>;
DEFINE FIELD OVERWRITE providers ON stored_dependency TYPE array<string>;
DEFINE INDEX OVERWRITE stored_dependency_providers ON stored_dependency FIELDS providers.*;
DEFINE INDEX OVERWRITE stored_dependency_observed_owners ON stored_dependency FIELDS observed_owner_keys.*;
DEFINE INDEX OVERWRITE stored_dependency_exact ON stored_dependency FIELDS exact.*;
DEFINE INDEX OVERWRITE stored_dependency_declarations ON stored_dependency FIELDS declarations.*;
DEFINE INDEX OVERWRITE stored_dependency_owners ON stored_dependency FIELDS owner_keys.*;

DEFINE TABLE OVERWRITE stored_scan SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE key ON stored_scan TYPE string;
DEFINE FIELD OVERWRITE token ON stored_scan TYPE string;
DEFINE FIELD OVERWRITE cursor ON stored_scan TYPE option<string>;
DEFINE FIELD OVERWRITE done ON stored_scan TYPE bool;
DEFINE FIELD OVERWRITE outputs ON stored_scan TYPE array<string> DEFAULT [];
DEFINE INDEX OVERWRITE stored_scan_outputs ON stored_scan FIELDS done, outputs.*;
DEFINE FIELD OVERWRITE turn ON stored_scan TYPE int DEFAULT 0;
DEFINE FIELD OVERWRITE priority ON stored_scan TYPE int DEFAULT 0;
DEFINE INDEX OVERWRITE stored_scan_order ON stored_scan FIELDS done, priority, turn, key;

DEFINE TABLE OVERWRITE stored_production SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE key ON stored_production TYPE string;
DEFINE FIELD OVERWRITE executable ON stored_production TYPE option<string>;
DEFINE FIELD OVERWRITE address ON stored_production TYPE string;
DEFINE FIELD OVERWRITE declaration ON stored_production TYPE string;
DEFINE FIELD OVERWRITE path ON stored_production TYPE string;
DEFINE FIELD OVERWRITE bindings ON stored_production TYPE array<string>;
DEFINE FIELD OVERWRITE owner_keys ON stored_production TYPE array<string>;
DEFINE INDEX OVERWRITE stored_production_key ON stored_production FIELDS key;
DEFINE INDEX OVERWRITE stored_production_query ON stored_production FIELDS declaration, bindings.*;
DEFINE INDEX OVERWRITE stored_production_owners ON stored_production FIELDS owner_keys.*;

DEFINE TABLE OVERWRITE stored_provider SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE token ON stored_provider TYPE option<string>;

DEFINE TABLE OVERWRITE stored_binding_error SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE key ON stored_binding_error TYPE string;
DEFINE FIELD OVERWRITE reason ON stored_binding_error TYPE string;
DEFINE FIELD OVERWRITE executable ON stored_binding_error TYPE option<string>;
DEFINE FIELD OVERWRITE owner_keys ON stored_binding_error TYPE array<string>;
DEFINE FIELD OVERWRITE owners ON stored_binding_error TYPE string;
DEFINE INDEX OVERWRITE stored_binding_error_key ON stored_binding_error FIELDS key UNIQUE;
DEFINE INDEX OVERWRITE stored_binding_error_owners ON stored_binding_error FIELDS owner_keys.*;

DEFINE TABLE OVERWRITE stored_discovery SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE publication ON stored_discovery TYPE option<string>;
DEFINE FIELD OVERWRITE source ON stored_discovery TYPE string;

DEFINE TABLE OVERWRITE stored_deadline SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE deadline ON stored_deadline TYPE string;
DEFINE FIELD OVERWRITE subscription ON stored_deadline TYPE string;
DEFINE FIELD OVERWRITE address ON stored_deadline TYPE string;
DEFINE FIELD OVERWRITE at ON stored_deadline TYPE int;
DEFINE FIELD OVERWRITE armed ON stored_deadline TYPE bool;
DEFINE FIELD OVERWRITE ran ON stored_deadline TYPE array<string>;
DEFINE FIELD OVERWRITE schedule ON stored_deadline TYPE option<string>;
DEFINE FIELD OVERWRITE owners ON stored_deadline TYPE string;
DEFINE FIELD OVERWRITE owner_keys ON stored_deadline TYPE array<string>;
DEFINE INDEX OVERWRITE stored_deadline_order ON stored_deadline FIELDS armed, at;
DEFINE INDEX OVERWRITE stored_deadline_subscription ON stored_deadline FIELDS subscription;
DEFINE INDEX OVERWRITE stored_deadline_address ON stored_deadline FIELDS address;
DEFINE INDEX OVERWRITE stored_deadline_owners ON stored_deadline FIELDS owner_keys.*;

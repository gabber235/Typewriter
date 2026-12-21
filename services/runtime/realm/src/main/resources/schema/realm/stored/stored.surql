DEFINE TABLE OVERWRITE stored_value SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE address ON stored_value TYPE string;
DEFINE FIELD OVERWRITE declaration ON stored_value TYPE string;
DEFINE FIELD OVERWRITE path ON stored_value TYPE string;
DEFINE FIELD OVERWRITE owners ON stored_value TYPE array<string>;
DEFINE FIELD OVERWRITE bindings ON stored_value TYPE array<string>;
DEFINE FIELD OVERWRITE value ON stored_value TYPE string;
DEFINE INDEX OVERWRITE stored_declaration ON stored_value FIELDS declaration;
DEFINE INDEX OVERWRITE stored_owners ON stored_value FIELDS owners;
DEFINE INDEX OVERWRITE stored_bindings ON stored_value FIELDS declaration, bindings;
DEFINE INDEX OVERWRITE stored_value_order ON stored_value FIELDS declaration, address;

DEFINE TABLE OVERWRITE stored_owner SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE lifetime ON stored_owner TYPE string;

DEFINE TABLE OVERWRITE stored_state SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE value ON stored_state TYPE option<string>;
DEFINE FIELD OVERWRITE number ON stored_state TYPE option<int>;

DEFINE TABLE OVERWRITE stored_decision SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE reason ON stored_decision TYPE option<string>;

DEFINE TABLE OVERWRITE stored_progress SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE prefix ON stored_progress TYPE int;

DEFINE TABLE OVERWRITE stored_invalidation SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE sequence ON stored_invalidation TYPE int;
DEFINE FIELD OVERWRITE changes ON stored_invalidation TYPE string;
DEFINE FIELD OVERWRITE before ON stored_invalidation TYPE string;
DEFINE FIELD OVERWRITE population ON stored_invalidation TYPE array<string>;
DEFINE FIELD OVERWRITE lifetimes ON stored_invalidation TYPE string;
DEFINE FIELD OVERWRITE cursor ON stored_invalidation TYPE option<string>;
DEFINE INDEX OVERWRITE stored_invalidation_order ON stored_invalidation FIELDS sequence;

DEFINE TABLE OVERWRITE stored_work SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE key ON stored_work TYPE string;
DEFINE FIELD OVERWRITE token ON stored_work TYPE string;
DEFINE FIELD OVERWRITE owners ON stored_work TYPE string;
DEFINE FIELD OVERWRITE owner_keys ON stored_work TYPE array<string>;
DEFINE FIELD OVERWRITE earliest ON stored_work TYPE int;
DEFINE FIELD OVERWRITE before ON stored_work TYPE string;
DEFINE FIELD OVERWRITE after ON stored_work TYPE string;
DEFINE FIELD OVERWRITE priority ON stored_work TYPE int DEFAULT 0;
DEFINE FIELD OVERWRITE turn ON stored_work TYPE int DEFAULT 0;
DEFINE INDEX OVERWRITE stored_work_order ON stored_work FIELDS earliest, key;
DEFINE INDEX OVERWRITE stored_work_priority ON stored_work FIELDS priority, turn, earliest, key;
DEFINE INDEX OVERWRITE stored_work_owners ON stored_work FIELDS owner_keys;

DEFINE TABLE OVERWRITE stored_dependency SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE key ON stored_dependency TYPE string;
DEFINE FIELD OVERWRITE owners ON stored_dependency TYPE string;
DEFINE FIELD OVERWRITE owner_keys ON stored_dependency TYPE array<string>;
DEFINE FIELD OVERWRITE exact ON stored_dependency TYPE array<string>;
DEFINE FIELD OVERWRITE queries ON stored_dependency TYPE array<string>;
DEFINE FIELD OVERWRITE declarations ON stored_dependency TYPE array<string>;
DEFINE FIELD OVERWRITE publication ON stored_dependency TYPE string;
DEFINE FIELD OVERWRITE expected ON stored_dependency TYPE string;
DEFINE FIELD OVERWRITE membership ON stored_dependency TYPE string;
DEFINE FIELD OVERWRITE lifetimes ON stored_dependency TYPE string;
DEFINE FIELD OVERWRITE absent_owners ON stored_dependency TYPE array<string>;
DEFINE INDEX OVERWRITE stored_dependency_exact ON stored_dependency FIELDS exact;
DEFINE INDEX OVERWRITE stored_dependency_declarations ON stored_dependency FIELDS declarations;
DEFINE INDEX OVERWRITE stored_dependency_owners ON stored_dependency FIELDS owner_keys;

DEFINE TABLE OVERWRITE stored_scan SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE key ON stored_scan TYPE string;
DEFINE FIELD OVERWRITE token ON stored_scan TYPE string;
DEFINE FIELD OVERWRITE cursor ON stored_scan TYPE option<string>;
DEFINE FIELD OVERWRITE done ON stored_scan TYPE bool;
DEFINE FIELD OVERWRITE turn ON stored_scan TYPE int DEFAULT 0;
DEFINE INDEX OVERWRITE stored_scan_order ON stored_scan FIELDS done, turn, key;

DEFINE TABLE OVERWRITE stored_production SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE key ON stored_production TYPE string;
DEFINE FIELD OVERWRITE owner_keys ON stored_production TYPE array<string>;
DEFINE FIELD OVERWRITE outputs ON stored_production TYPE array<string>;
DEFINE INDEX OVERWRITE stored_production_outputs ON stored_production FIELDS outputs;
DEFINE INDEX OVERWRITE stored_production_owners ON stored_production FIELDS owner_keys;

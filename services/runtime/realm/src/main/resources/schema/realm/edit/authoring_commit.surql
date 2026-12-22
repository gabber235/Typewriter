DEFINE TABLE OVERWRITE authoring_commit SCHEMAFULL TYPE NORMAL PERMISSIONS NONE;
DEFINE FIELD OVERWRITE position ON authoring_commit TYPE int;
DEFINE FIELD OVERWRITE caller_kind ON authoring_commit TYPE string;
DEFINE FIELD OVERWRITE caller_id ON authoring_commit TYPE string;
DEFINE FIELD OVERWRITE submission ON authoring_commit TYPE string;
DEFINE FIELD OVERWRITE request ON authoring_commit TYPE string;
DEFINE FIELD OVERWRITE content ON authoring_commit TYPE string;
DEFINE INDEX OVERWRITE authoring_commit_position ON authoring_commit FIELDS position UNIQUE;
DEFINE INDEX OVERWRITE authoring_commit_submission ON authoring_commit FIELDS caller_kind, caller_id, submission UNIQUE;

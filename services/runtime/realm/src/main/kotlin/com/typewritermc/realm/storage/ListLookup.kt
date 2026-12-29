package com.typewritermc.realm.storage

/**
 * A list in a table whose items are each in an index, so that the rows holding one of some values are found without reading the
 * others. The [index] has to be over `list.*`, and is named in the question, since the database reads the whole table when it
 * does not know that index. It never uses one for a `DELETE` with a condition, which therefore takes the rows found here.
 */
internal enum class ListLookup(
    val table: String,
    val list: String,
    val index: String,
) {
    ValueOwners("stored_value", "owners", "stored_owners"),
    ValueMentions("stored_value", "mentions", "stored_mentions"),
    OwnerParents("stored_owner", "parents", "stored_parents"),
    InvalidationSources("stored_invalidation", "sources", "stored_invalidation_sources"),
    DependencyExact("stored_dependency", "exact", "stored_dependency_exact"),
    DependencyDeclarations("stored_dependency", "declarations", "stored_dependency_declarations"),
    DependencyObservedOwners("stored_dependency", "observed_owner_keys", "stored_dependency_observed_owners"),
    DependencyProviders("stored_dependency", "providers", "stored_dependency_providers"),
    DependencyOwners("stored_dependency", "owner_keys", "stored_dependency_owners"),
    WorkOwners("stored_work", "owner_keys", "stored_work_owners"),
    RefusalOwners("stored_refusal", "owner_keys", "stored_refusal_owners"),
    ProductionOwners("stored_production", "owner_keys", "stored_production_owners"),
    BindingErrorOwners("stored_binding_error", "owner_keys", "stored_binding_error_owners"),
    DeadlineOwners("stored_deadline", "owner_keys", "stored_deadline_owners"),
    ;

    /** Asks for [what] of the rows whose [list] holds one of the values that are given under the name of the list. */
    fun asking(what: String): String = "SELECT $what FROM $table WITH INDEX $index WHERE $list CONTAINSANY \$$list"
}

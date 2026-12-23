package com.typewritermc.realm.routes

import skirout.editor.v1.search.RealmPresentationSearchRequest
import skirout.editor.v1.search.RealmSearchQuery
import skirout.editor.v1.type_catalog.CapabilityId
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeTemplate

/** The identity a member's panel gave the search of [validSearchRequest]. */
internal val searchId = PresentationSearchId(user = "member", search = "search")

/** A presentation search request for a text capability over the subscription "search", valid for every source. */
internal fun validSearchRequest() =
    RealmPresentationSearchRequest(
        subscriptionId = "search",
        generation = CatalogGeneration(value = "generation"),
        capabilityId = CapabilityId(value = "capability"),
        payload = DataValue.StringValueWrapper("server"),
        resultType = TypeTemplate.ScalarWrapper(ScalarKind.TEXT),
        operationContext = null,
        query =
            RealmSearchQuery(
                normalizedQuery = "alex",
                terms = listOf("alex"),
                selectors = emptyList(),
                selectorExpression = null,
            ),
    )

/** One search result value per text, of the type [validSearchRequest] asks for. */
internal fun texts(vararg texts: String): List<DataValue> = texts.map(DataValue::StringValueWrapper)

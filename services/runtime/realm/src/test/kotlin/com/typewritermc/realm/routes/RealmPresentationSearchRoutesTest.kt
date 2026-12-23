package com.typewritermc.realm.routes

import com.typewritermc.types.template
import com.typewritermc.types.toTemplate
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import skirout.editor.v1.operation.ResourceOperationId
import skirout.editor.v1.search.RealmPresentationSearchStatus
import skirout.editor.v1.search.RealmPresentationSearchUpdate
import skirout.editor.v1.search.RealmSearchQuery
import skirout.editor.v1.search.RealmSearchSelector
import skirout.editor.v1.search.RealmSearchSelectorExpression
import skirout.editor.v1.search.RealmSearchSelectorOperator
import skirout.editor.v1.type_catalog.CapabilityId
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeTemplate

val RealmPresentationSearchRoutesTest by testSuite {
    test("unavailable source returns a correlated typed diagnostic") {
        runTest {
            val response = UnavailableRealmPresentationSearchSource().watch(searchId, validSearchRequest()) { }

            val unavailable = response as RealmPresentationSearchUpdate.UnavailableErrorWrapper
            unavailable.value.subscriptionId shouldBe "search"
            unavailable.value.diagnostics
                .single()
                .message shouldBe "Realm presentation search source is unavailable"
        }
    }

    test("invalid request is rejected before a source can start") {
        val invalid =
            validSearchRequest().copy(
                capabilityId = CapabilityId(value = ""),
                payload = DataValue.UNKNOWN,
                resultType = TypeTemplate.UNKNOWN,
            )

        val response = requireNotNull(invalidRealmPresentationSearchRequest(invalid)) as RealmPresentationSearchUpdate.SnapshotWrapper

        response.value.status shouldBe RealmPresentationSearchStatus.SEARCH_FAILED_ERROR
        response.value.diagnostics.map { it.message } shouldContainExactly
            listOf(
                "Realm search capability ID must not be blank",
                "Realm presentation search payload is missing",
                "Realm presentation search result type is missing",
            )
    }

    test("an unknown selector operator is rejected before a source can start") {
        val selector =
            RealmSearchSelectorExpression.createSelector(selectorId = "type", key = "type", value = "npc")
        val invalid =
            validSearchRequest().copy(
                query =
                    RealmSearchQuery.partial(
                        normalizedQuery = "alex",
                        selectors = listOf(RealmSearchSelector(selectorId = "type", key = "type", value = "npc")),
                        selectorExpression =
                            RealmSearchSelectorExpression.createBinary(
                                operator_ = RealmSearchSelectorOperator.UNKNOWN,
                                left = selector,
                                right = selector,
                            ),
                    ),
            )

        val response = requireNotNull(invalidRealmPresentationSearchRequest(invalid)) as RealmPresentationSearchUpdate.SnapshotWrapper

        response.value.status shouldBe RealmPresentationSearchStatus.SEARCH_FAILED_ERROR
        response.value.diagnostics
            .single()
            .message shouldBe "Realm search selector expression contains an unknown operator"
    }

    test("mismatched source subscriptions become correlated error snapshots") {
        val response = invalidRealmPresentationSearchResponse("search") as RealmPresentationSearchUpdate.SnapshotWrapper

        response.value.subscriptionId shouldBe "search"
        response.value.status shouldBe RealmPresentationSearchStatus.SEARCH_FAILED_ERROR
        response.value.diagnostics
            .single()
            .message shouldBe "Realm presentation search response used a different subscription ID"
    }
}

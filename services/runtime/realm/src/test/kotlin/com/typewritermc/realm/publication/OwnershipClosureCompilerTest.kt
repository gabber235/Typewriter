package com.typewritermc.realm.publication

import com.typewritermc.authoring.descendants
import com.typewritermc.authoring.of
import com.typewritermc.engine.ResourceGraphCompileResult
import com.typewritermc.engine.dataValue
import com.typewritermc.types.fieldMap
import com.typewritermc.types.namedUse
import com.typewritermc.types.of
import com.typewritermc.types.payload
import com.typewritermc.types.qualified
import com.typewritermc.types.relation
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.compiled_content.CompiledEdgeOrigin
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

val OwnershipClosureCompilerTest by testSuite {
    val pageId = ResourceId(value = "page")

    val childId = ResourceId(value = "child")

    val missingId = ResourceId(value = "missing")

    test("one sided ownership links compile the complete owned shard") {
        val result =
            compileOwnershipClosure(mapOf(pageId to ownershipPageRecord(listOf(childId)), childId to ownershipChildRecord("first")), pageId)

        result as ResourceGraphCompileResult.Success
        result.shard.facts.resources
            .map { it.key.source }
            .toSet() shouldBe setOf(pageId, childId)
        result.shard.facts.edges.single().let { edge ->
            edge.source.source shouldBe pageId
            edge.target.source shouldBe childId
            edge.relation shouldBe OWNERSHIP_RELATION
        }
    }

    test("authored content changes produce a new shard identity") {
        val first =
            compileOwnershipClosure(mapOf(pageId to ownershipPageRecord(listOf(childId)), childId to ownershipChildRecord("first")), pageId)
        val second =
            compileOwnershipClosure(
                mapOf(pageId to ownershipPageRecord(listOf(childId)), childId to ownershipChildRecord("second")),
                pageId,
            )

        first as ResourceGraphCompileResult.Success
        second as ResourceGraphCompileResult.Success
        (second.inputFingerprint == first.inputFingerprint) shouldBe false
        (second.shard.digest == first.shard.digest) shouldBe false
    }

    test("a field the author left to its default is published with that default") {
        val result = compileOwnershipClosure(mapOf(childId to ownershipChildRecord("first")), childId) as ResourceGraphCompileResult.Success
        val published =
            result.shard.facts.resources
                .single()
                .value.payload as DataValue.RecordWrapper

        published.value.fieldMap shouldBe
            mapOf("value" to DataValue.StringValueWrapper("first"), "caption" to DataValue.StringValueWrapper("untitled"))
    }

    test("a nested compilation unit is its own shard, not part of its owner's") {
        val nested = ResourceId(value = "nested")
        val records =
            mapOf(
                pageId to ownershipPageRecord(listOf(childId, nested)),
                childId to ownershipChildRecord("first"),
                nested to ownershipNestedRecord(),
            )
        val page = compileOwnershipClosure(records, pageId) as ResourceGraphCompileResult.Success
        val unit = compileOwnershipClosure(records, nested) as ResourceGraphCompileResult.Success

        page.shard.facts.resources
            .map { it.key.source }
            .toSet() shouldBe setOf(pageId, childId)
        page.shard.facts.edges
            .map { it.target.source }
            .toSet() shouldBe setOf(childId, nested)
        unit.shard.facts.resources
            .map { it.key.source } shouldBe listOf(nested)
    }

    test("what is only for authors is left out of the shard, and changing it changes nothing published") {
        val remark = ResourceId(value = "remark")

        suspend fun compiled(words: String) =
            compileOwnershipClosure(
                mapOf(
                    pageId to ownershipPageRecord(listOf(remark, childId)),
                    childId to ownershipChildRecord("first"),
                    remark to ownershipRemarkRecord(words),
                ),
                pageId,
            ) as ResourceGraphCompileResult.Success
        val first = compiled("Check this")
        val second = compiled("Checked")

        first.shard.facts.resources
            .map { it.key.source }
            .toSet() shouldBe setOf(pageId, childId)
        first.shard.facts.edges
            .map { it.target.source } shouldBe listOf(childId)
        first.shard.facts.resources
            .flatMap { it.dataValue.descendants() }
            .mapNotNull { (it.value as? DataValue.LinkWrapper)?.value?.target?.resource } shouldBe listOf(childId)
        second.inputFingerprint shouldBe first.inputFingerprint
        second.shard.digest shouldBe first.shard.digest
    }

    test("a field that needs something only for authors blocks publication where it names it") {
        val remark = ResourceId(value = "remark")
        val result =
            compileOwnershipClosure(
                mapOf(pageId to ownershipFavouriteRecord(remark), remark to ownershipRemarkRecord("Check this")),
                pageId,
            ) as ResourceGraphCompileResult.Blocked

        result.diagnostics.map { it.code to it.primary } shouldBe
            listOf(
                "authoring_only_reference" to
                    ValueLocation.of(pageId, ValuePath(segments = listOf(PathSegment.createField(name = "favourite")))),
            )
    }

    test("a missing owned resource blocks publication as a finding on the page that links it") {
        val blockers = ownershipBlockers(mapOf(pageId to ownershipPageRecord(listOf(missingId))))

        blockers.map { it.code to it.primary } shouldContain ("target_resource_missing" to ValueLocation.of(pageId, ownershipChildPath(0)))
    }

    test("a resource two pages own blocks the shard of each, so it is never published twice") {
        val other = ResourceId(value = "other")
        val records =
            mapOf(
                pageId to ownershipPageRecord(listOf(childId)),
                other to ownershipPageRecord(listOf(childId)),
                childId to ownershipChildRecord("child"),
            )

        listOf(pageId, other).forEach { root ->
            val result = compileOwnershipClosure(records, root) as ResourceGraphCompileResult.Blocked
            result.diagnostics.map { it.code to it.primary } shouldBe listOf("multiple_immediate_owners" to ValueLocation.of(childId))
        }
    }

    test("parallel occurrences retain distinct endpoint locations") {
        val result =
            compileOwnershipClosure(
                mapOf(pageId to ownershipPageRecord(listOf(childId, childId)), childId to ownershipChildRecord("child")),
                pageId,
            )
                as ResourceGraphCompileResult.Success

        result.shard.facts.edges
            .map { (it.origin as CompiledEdgeOrigin.RelationWrapper).value.firstLocation }
            .toSet() shouldBe setOf(ownershipChildPath(0), ownershipChildPath(1))
    }

    test("a resource whose type the catalog no longer declares blocks its shard with unresolved_type") {
        val unavailable =
            AuthoringRecord.of(
                TypeSelection.of(TypeDefinitionId.qualified("removed", "page").namedUse()),
                mapOf("legacy" to DataValue.StringValueWrapper("preserved")),
            )
        val result = compileOwnershipClosure(mapOf(pageId to unavailable), pageId) as ResourceGraphCompileResult.Blocked

        result.diagnostics.map { it.code to it.primary } shouldBe listOf("unresolved_type" to ValueLocation.of(pageId))
    }

    test("a broken ownership link leaves an independent page's shard whole, and is no edge of its own page's shard") {
        val other = ResourceId(value = "other")
        val records = mapOf(pageId to ownershipPageRecord(listOf(missingId)), other to ownershipPageRecord(emptyList()))

        // The link's finding blocks publish; the compiler reads only the links the graph judged whole.
        (compileOwnershipClosure(records, pageId) as ResourceGraphCompileResult.Success)
            .shard.facts.edges
            .shouldBeEmpty()
        val independent = compileOwnershipClosure(records, other) as ResourceGraphCompileResult.Success
        independent.shard.facts.resources
            .map { it.key.source } shouldBe listOf(other)
    }

    test("a broken ownership link leaves the resource it names out of its owner's shard, and blocks publish at the link") {
        val other = ResourceId(value = "other")
        // A page is no child, so the page's link to the other page is broken although the other page exists.
        val records = mapOf(pageId to ownershipPageRecord(listOf(other)), other to ownershipPageRecord(emptyList()))

        (compileOwnershipClosure(records, pageId) as ResourceGraphCompileResult.Success)
            .shard.facts.resources
            .map { it.key.source } shouldBe listOf(pageId)
        ownershipBlockers(records).map { it.primary } shouldContain ValueLocation.of(pageId, ownershipChildPath(0))
    }

    test("publication reports an unset required field as unfinished") {
        val missing = AuthoringRecord.of(ownershipChildRecord("draft").configuration, emptyMap())
        val records = mapOf(pageId to ownershipPageRecord(listOf(childId)), childId to missing)
        val blocked = compileOwnershipClosure(records, pageId) as ResourceGraphCompileResult.Blocked
        blocked.diagnostics.map { it.code to it.primary?.resource } shouldBe listOf("unfinished_value" to childId)
    }

    test("a complete sibling cannot hide an unfinished owned resource") {
        val sibling = ResourceId(value = "sibling")
        val unfinished = AuthoringRecord.of(ownershipChildRecord("draft").configuration, mapOf("value" to DataValue.UNFILLED))
        val original = mapOf(pageId to ownershipPageRecord(listOf(childId)), childId to unfinished)
        val findings =
            listOf(original, original + (sibling to ownershipChildRecord("complete"))).map { records ->
                (compileOwnershipClosure(records, pageId) as ResourceGraphCompileResult.Blocked).diagnostics
            }

        findings[0] shouldBe findings[1]
        findings[0].map { it.code to it.primary?.resource } shouldBe listOf("unfinished_value" to childId)
    }
}

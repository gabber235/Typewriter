package com.typewritermc.realm.authoring

import com.typewritermc.authoring.edit.ResourceValueMapper
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.payload
import com.typewritermc.realm.edit.NESTED_FIRST
import com.typewritermc.realm.edit.NODE
import com.typewritermc.realm.edit.PARENT_FIRST
import com.typewritermc.realm.edit.link
import com.typewritermc.realm.edit.linkItems
import com.typewritermc.realm.edit.nestedRelation
import com.typewritermc.realm.edit.node
import com.typewritermc.realm.edit.nodeCatalog
import com.typewritermc.realm.edit.occurrence
import com.typewritermc.realm.edit.parentRelation
import com.typewritermc.realm.edit.path
import com.typewritermc.realm.edit.wrapper
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

val LinkSlotTest by testSuite {
    val holder = ResourceId(value = "holder")
    val target = ResourceId(value = "target")
    // The wrapper field keeps a whole node: its own type is no wrapper, and the node it holds has a nested link.
    val kept =
        node(
            wrapper =
                DataValue.named(
                    NODE.namedUse(),
                    DataValue.RecordWrapper(node(wrapper = wrapper(link(NESTED_FIRST, target))).payload),
                ),
        )
    val keptLink = ValueLocation.of(holder, path("wrapper").field("wrapper").field("inner"))

    test("a link inside a kept value whose own type no longer fits its position keeps its slot") {
        nodeCatalog(nestedRelation()).lease().use { lease ->
            ResourceValueMapper.expectedTarget(occurrence(NESTED_FIRST, keptLink, target), kept, lease.checked).shouldNotBeNull()
        }
    }

    test("link evidence takes a kept value whose own type no longer fits as a form and reads no link inside it") {
        val catalog = nodeCatalog(nestedRelation())
        val evidence = catalog.lease().use { ResourceValueMapper.declaredEvidence(NESTED_FIRST, holder, kept, it.checked) }

        evidence.forms shouldContain ValueLocation.of(holder, path("wrapper"))
        evidence.values.shouldBeEmpty()
    }

    test("a new item of a collection of links accepts what an item already there accepts") {
        val children = path("children")
        val (added, present) =
            nodeCatalog(parentRelation()).lease().use { lease ->
                val record = node(children = linkItems(PARENT_FIRST, target))
                listOf(ItemId(value = "added"), ItemId(value = target.value)).map { item ->
                    ResourceValueMapper.expectedTarget(
                        occurrence(PARENT_FIRST, ValueLocation.of(holder, children.item(item)), target),
                        record,
                        lease.checked,
                    )
                }
            }

        present.shouldNotBeNull()
        added shouldBe present
    }
}

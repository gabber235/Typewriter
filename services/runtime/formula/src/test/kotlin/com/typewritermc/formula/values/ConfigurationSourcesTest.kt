package com.typewritermc.formula.values

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.configurations.ConfigurationScopeRealmDefinition
import com.typewritermc.configurations.ConfigurationScopeTargetedDefinition
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.ConfigurationSets
import com.typewritermc.configurations.ConfigurationTargets
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.testing.RecordSource
import com.typewritermc.formula.testing.read
import com.typewritermc.formula.testing.smithUse
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.setValue
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

val ConfigurationSourcesTest by testSuite {
    test("overlapping targets keep distinct inherited tails") {
        val section = ResourceId(value = "configurations")
        val book = ResourceId(value = "book")
        val a = ResourceId(value = "a")
        val b = ResourceId(value = "b")
        val r = ResourceId(value = "r")
        val s = ResourceId(value = "s")
        val realm = ResourceId(value = "realm")

        fun link(
            id: ResourceId,
            endpoint: EndpointId,
        ) = ListItem(
            id = ItemId(value = id.value),
            value = DataValue.createLink(endpoint = endpoint, target = LinkTarget(resource = id, opposite = null)),
        )

        fun order(vararg sets: ResourceId) =
            AuthoringRecord.of(
                TypeSelection.of(ConfigurationsDefinition.id),
                mapOf("sets" to DataValue.listValue(sets.map { link(it, ConfigurationSets.contract.first.id) })),
            )

        fun layer(
            scope: DataValue,
            vararg fields: Pair<String, DataValue>,
        ) = AuthoringRecord.of(
            TypeSelection.of(ConfigurationSetDefinition.id, mapOf(0 to smithUse)),
            mapOf(
                "scope" to scope,
                "values" to DataValue.named(StandardTypes.Patch.id.namedUse(listOf(smithUse)), DataValue.record(*fields)),
            ),
        )

        fun targets(vararg subjects: ResourceId) =
            layer(
                DataValue.named(
                    ConfigurationScopeTargetedDefinition.use,
                    DataValue.record("targets" to DataValue.setValue(subjects.map { link(it, ConfigurationTargets.contract.first.id) })),
                ),
            )

        val global = DataValue.named(ConfigurationScopeRealmDefinition.use, DataValue.UNIT)
        var source =
            RecordSource(
                mapOf(
                    section to order(realm, r, s),
                    r to targets(book),
                    s to targets(book, a),
                    realm to layer(global, "name" to DataValue.StringValueWrapper("Default")),
                ),
                owners = mapOf(a to book, b to book),
            )
        val graph = TrackedGraph<ValueSource>(source)

        fun chain(subject: ResourceId) = graph.read(ConfigurationSources(section, smithUse, subject))

        fun change(
            id: ResourceId,
            record: AuthoringRecord,
        ) {
            val previous = source.records[id]
            source = source.copy(records = source.records + (id to record))
            graph.advance(source, valueChanges(id, previous, record).toSet())
        }

        chain(a) shouldBe listOf(s, r, realm)
        chain(b) shouldBe listOf(r, s, realm)
        val path = ValuePath.root.field("name")

        fun cursor(subject: ResourceId) = ConfigurationCursor(ConfigurationSources(section, smithUse, subject), "style", path)

        fun location(id: ResourceId) = ValueLocation.of(id).field("values").field("name")
        graph.read(cursor(a))?.at shouldBe location(realm)
        val scope = requireNotNull(targets(book).field("scope"))
        change(r, layer(scope, "name" to DataValue.UNFILLED))
        val first = requireNotNull(graph.read(cursor(a)))
        first.at shouldBe location(r)
        graph.read(first.inherited)?.at shouldBe location(realm)
        change(s, layer(requireNotNull(targets(book, a).field("scope")), "name" to DataValue.StringValueWrapper("")))
        graph.read(cursor(a))?.at shouldBe location(s)
        graph.read(cursor(b))?.at shouldBe location(r)
        graph.read(requireNotNull(graph.read(cursor(b))).inherited)?.at shouldBe location(s)
        graph.read(first.inherited)?.at shouldBe location(realm)
        change(section, order(realm, s, r))
        chain(b) shouldBe listOf(s, r, realm)
        change(s, targets())
        chain(a) shouldBe listOf(r, realm)
        change(s, targets(b))
        chain(a) shouldBe listOf(r, realm)
        chain(b) shouldBe listOf(s, r, realm)
    }
}

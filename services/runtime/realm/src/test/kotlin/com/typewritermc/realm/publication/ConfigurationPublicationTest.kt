package com.typewritermc.realm.publication

import com.typewritermc.authoring.GraphPlacementDefinition
import com.typewritermc.authoring.field
import com.typewritermc.authoring.height
import com.typewritermc.authoring.item
import com.typewritermc.authoring.patch
import com.typewritermc.authoring.root
import com.typewritermc.authoring.width
import com.typewritermc.authoring.x
import com.typewritermc.authoring.y
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.configurations.ConfigurationSet
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.Configurations
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.configurations.configured
import com.typewritermc.library.LibraryDefinition
import com.typewritermc.realm.authoring.AuthoringViewDelta
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.itemIds
import com.typewritermc.types.Ref
import com.typewritermc.types.toResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.publication.PublicationStatus
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

val ConfigurationPublicationTest by testSuite {
    test("removing the last required source refuses publication and keeps the selected content") {
        val style = GraphPlacementDefinition
        val catalog = RealmCatalog(uses = mapOf("layout" to LibraryDefinition.configured(style)))
        RealmFixture.core(catalog = catalog).use { realm ->
            val library = realm.singleOf(LibraryDefinition.id)
            val section = realm.singleOf(ConfigurationsDefinition.id)
            val set = ResourceId(value = "layout")
            val order =
                realm.encoder.record(
                    ConfigurationsDefinition.typeUse,
                    Configurations(listOf(Ref(set.toResourceId(), ValuePath.root.field("section")))),
                )

            fun layer(supplyX: Boolean) =
                realm.encoder.record(
                    ConfigurationSetDefinition.of(style).typeUse,
                    ConfigurationSet(
                        Ref(section.toResourceId(), ValuePath.root.field("sets").item(order.itemIds("sets").single())),
                        "Layout",
                        ConfigurationScope.Realm,
                        style.patch {
                            if (supplyX) x(4)
                            y(1)
                            width(1)
                            height(1)
                        },
                    ),
                )
            val fixture =
                PublicationFixture(
                    initial = realm.resources + mapOf(section to order, set to layer(true)),
                    catalog = realm.views.read { it.catalog.retain() },
                )
            try {
                val released = fixture.release()
                fixture.views.install(fixture.views.prepare(AuthoringViewDelta(mapOf(set to layer(false)))))
                fixture.publisher.refresh()
                val blocked =
                    fixture.publisher.views.value.status
                        .shouldBeInstanceOf<PublicationStatus.BlockedWrapper>()
                        .value
                val finding = blocked.blockers.first.details
                finding.code shouldBe "configuration_missing"
                finding.primary?.resource shouldBe library
                finding.message shouldContain "layout"
                finding.message shouldContain "x"
                fixture.results.selected() shouldBe released.content
                fixture.views.install(fixture.views.prepare(AuthoringViewDelta(mapOf(set to layer(true)))))
                fixture.publisher.refresh()
                fixture.publisher.views.value.status
                    .shouldBeInstanceOf<PublicationStatus.CurrentWrapper>()
            } finally {
                fixture.close()
            }
        }
    }
}

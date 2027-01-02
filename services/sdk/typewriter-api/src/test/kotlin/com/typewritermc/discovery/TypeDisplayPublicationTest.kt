package com.typewritermc.discovery

import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.discovery.GeneratedTypeProvider
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.PageDefinition
import com.typewritermc.library.TagDefinition
import com.typewritermc.testkit.generatedProviders
import com.typewritermc.testkit.origin
import com.typewritermc.types.Color
import com.typewritermc.types.ColorDefinition
import com.typewritermc.types.Icon
import com.typewritermc.types.TypeDisplay
import com.typewritermc.types.toWire
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.CatalogGeneration
import java.lang.reflect.Modifier
import java.util.Collections

val TypeDisplayPublicationTest by testSuite {
    test("generated display metadata survives catalog assembly and wire encoding") {
        val expected =
            TypeDisplay(
                name = "Book",
                description = "Groups pages that belong together, such as the chapters of a quest.",
                icon = Icon.Iconify("material-symbols:book"),
                color = Color(0xFF3F51B5u),
            )
        val providers =
            generatedProviders<GeneratedTypeProvider>(GeneratedProviderKind.Type)
                .distinctBy { provider -> provider.definition.id }
        val origin = origin("type_display", "test:type_display")
        val assembly =
            CatalogContributions(
                declarations = providers.map { provider -> OwnedTypeDeclaration(origin, provider.definition, provider.display) },
            ).assemble(CatalogAssemblyContext(CatalogGeneration(value = "type display publication")))

        val wireDisplay =
            assembly.editorCatalog.types
                .single { published -> published.definition == BookDefinition.declaration }
                .display
        wireDisplay shouldBe expected.toWire()
    }

    test("a type without a display annotation publishes its class name with the default icon and color") {
        val assembly =
            CatalogContributions(
                declarations =
                    generatedProviders<GeneratedTypeProvider>(GeneratedProviderKind.Type)
                        .distinctBy { provider -> provider.definition.id }
                        .map { provider ->
                            OwnedTypeDeclaration(origin("type_display", "test:type_display"), provider.definition, provider.display)
                        },
            ).assemble(CatalogAssemblyContext(CatalogGeneration(value = "default type display")))

        assembly.editorCatalog.types
            .single { it.definition == ColorDefinition.declaration }
            .display shouldBe
            TypeDisplay(name = "Color", description = "", icon = TypeDisplay.DEFAULT_ICON, color = TypeDisplay.DEFAULT_COLOR).toWire()
    }

    test("every resource type publishes its search key and other types publish none") {
        val providers =
            generatedProviders<GeneratedTypeProvider>(GeneratedProviderKind.Type).distinctBy { provider ->
                provider.definition.id
            }
        val origin = origin("type_display", "test:type_display")
        val published =
            CatalogContributions(
                declarations =
                    providers.map { provider ->
                        OwnedTypeDeclaration(origin, provider.definition, provider.display, searchKey = provider.searchKey)
                    },
            ).assemble(CatalogAssemblyContext(CatalogGeneration(value = "search keys")))
                .editorCatalog.types
                .associate { it.definition.id to it.searchKey }

        published[BookDefinition.id] shouldBe "book"
        published[PageDefinition.id] shouldBe "page"
        published[TagDefinition.id] shouldBe "tag"
        published[ColorDefinition.id] shouldBe null
    }
}

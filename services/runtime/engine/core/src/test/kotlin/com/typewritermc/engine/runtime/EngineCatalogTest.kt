package com.typewritermc.engine.runtime

import com.typewritermc.discovery.CatalogAssemblyContext
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.discovery.assemble
import com.typewritermc.engine.values.testing.coreContributions
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import skirout.editor.v1.type_catalog.CatalogGeneration

val EngineCatalogTest by testSuite {
    test("an engine declares every type as the realm that publishes to it does") {
        val engine = declared(EXECUTION_CATALOG_KINDS)
        // Presentations need the realm's runtime and describe how a type is shown, never the type itself.
        val realm = declared(GeneratedProviderKind.entries.toSet() - GeneratedProviderKind.Presentation)

        realm.filter { it !in engine }.map { it.id }.shouldBeEmpty()
    }
}

private fun declared(kinds: Set<GeneratedProviderKind>) =
    coreContributions(kinds).assemble(CatalogAssemblyContext(CatalogGeneration(value = "engine catalog test"))).editorCatalog.types.map {
        it.definition
    }

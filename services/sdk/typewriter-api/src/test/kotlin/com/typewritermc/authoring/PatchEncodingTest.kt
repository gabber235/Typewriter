package com.typewritermc.authoring

import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.title
import com.typewritermc.testkit.generatedProviders
import com.typewritermc.testkit.generatedTypeCatalog
import com.typewritermc.types.FactoryNativeBindingRegistry
import com.typewritermc.types.NativeBindingFactory
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.encodeGenerated
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.qualified
import com.typewritermc.types.record
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId

val PatchEncodingTest by testSuite {
    test("encoding a contribution checks each supplied field without requiring the owning link") {
        val catalog = generatedTypeCatalog("patch")
        val factories = generatedProviders<NativeBindingFactory>(GeneratedProviderKind.NativeBinding).distinctBy { it.provider }
        val bindings = FactoryNativeBindingRegistry(catalog, factories)
        val patch = BookDefinition.patch { title("") }
        val type = TypeDefinitionId.qualified("typewriter", "Patch").namedUse(listOf(BookDefinition.use.use))
        val checked = (catalog.resolve(type.use) as Resolution.Ready).value
        val binding = bindings.bind(checked)
        val encoded = binding.encodeGenerated(patch)
        encoded shouldBe DataValue.named(type, DataValue.record("title" to DataValue.StringValueWrapper("")))
        binding.decode((checked.complete(encoded) as CompletenessResult.Complete).value) shouldBe patch
    }
}

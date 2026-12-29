package com.typewritermc.identity

import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.restsOn
import com.typewritermc.testkit.generatedProviders
import com.typewritermc.testkit.generatedTypeCatalog
import com.typewritermc.types.FactoryNativeBindingRegistry
import com.typewritermc.types.NativeBindingFactory
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val ResourceIdentityTest by testSuite {
    test("a resource instance remains distinct and portable through the general identity codec") {
        val catalog = generatedTypeCatalog("resource identity")
        val factories =
            generatedProviders<NativeBindingFactory>(
                GeneratedProviderKind.NativeBinding,
            ).distinctBy(NativeBindingFactory::provider)
        val codec = StoredCodec(catalog, FactoryNativeBindingRegistry(catalog, factories))
        val root: Identity = ResourceIdentity<Resource>(ResourceId("reward"))
        val nested: Identity = ResourceIdentity<Resource>(ResourceId("reward"), InstancePath(listOf("room", "npc")))
        val single: Identity = ResourceIdentity<Resource>(ResourceId("reward"), InstancePath(listOf("room/npc")))

        (root == nested) shouldBe false
        (single == nested) shouldBe false
        codec.identity(codec.encode(nested)) shouldBe nested
    }
    test("a thing says which one it is through the general identity codec, also inside the keys of another") {
        val catalog = generatedTypeCatalog("thing identity")
        val factories =
            generatedProviders<NativeBindingFactory>(
                GeneratedProviderKind.NativeBinding,
            ).distinctBy(NativeBindingFactory::provider)
        val codec = StoredCodec(catalog, FactoryNativeBindingRegistry(catalog, factories))
        val club = Thing<Any?>(ResourceId("Party"), listOf(PlainKey("key", "[\"Red\"]")))
        val base = Thing<Any?>(ResourceId("Base"), listOf(OwningKey("key", club)))

        for (thing in listOf(club, base)) codec.identity(codec.encode(thing)) shouldBe thing
        // What a thing rests on is found the same way in Kotlin and in what is stored of it.
        val trophy = Thing<Any?>(ResourceId("Trophy"), listOf(OwningKey("key", base), PlainKey("place", "1")))
        trophy.restsOn shouldBe setOf(base, club)
        codec.encode(trophy).restsOn() shouldBe setOf(codec.encode(base), codec.encode(club))
    }
}

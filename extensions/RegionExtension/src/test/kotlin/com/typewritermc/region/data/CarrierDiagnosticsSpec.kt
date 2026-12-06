package com.typewritermc.region.data

import com.typewritermc.region.entries.audience.BoundaryProximityAudienceEntry
import com.typewritermc.region.entries.audience.InRegionAudienceEntry
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe

class CarrierDiagnosticsSpec : FunSpec({
    test("two regions carried by each other's audience form a cycle") {
        carrierCycles(mapOf("a" to "b", "b" to "a", "c" to null)) shouldBe setOf("a", "b")
    }

    test("a region carried by its own audience is a cycle") {
        carrierCycles(mapOf("a" to "a")) shouldBe setOf("a")
    }

    test("a chain that ends is not a cycle") {
        carrierCycles(mapOf("a" to "b", "b" to "c", "c" to null)) shouldBe emptySet()
    }

    test("a region that leads into a cycle is not part of it") {
        carrierCycles(mapOf("a" to "b", "b" to "c", "c" to "b")) shouldBe setOf("b", "c")
    }

    test("a region carried through a region that is not carried is not a cycle") {
        carrierCycles(mapOf("a" to "outside")) shouldBe emptySet()
    }

    test("an audience that reads an inline region reads no named region") {
        regionReadBy(InRegionAudienceEntry(region = RegionDefinitionData())) shouldBe null
        regionReadBy(BoundaryProximityAudienceEntry(region = RegionDefinitionData())) shouldBe null
    }
})

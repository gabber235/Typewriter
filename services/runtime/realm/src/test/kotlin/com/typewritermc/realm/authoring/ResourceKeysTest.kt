package com.typewritermc.realm.authoring

import com.typewritermc.checking.InputIdentity
import com.typewritermc.realm.formula.ContentFindings
import com.typewritermc.realm.formula.DynamicOf
import com.typewritermc.realm.formula.FitOf
import com.typewritermc.realm.formula.FormulasOf
import com.typewritermc.realm.formula.HoldsContent
import com.typewritermc.realm.formula.NamedAs
import com.typewritermc.realm.formula.OwnerChain
import com.typewritermc.realm.formula.OwnerOf
import com.typewritermc.realm.formula.OwnersOf
import com.typewritermc.realm.formula.StructureOf
import com.typewritermc.realm.formula.TypeValueOf
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldHaveSize
import skirout.kernel.v1.resource_id.ResourceId

val ResourceKeysTest by testSuite {
    test("the graph keys of one resource hash apart, so the graph's maps keep one short bin per key, not one per resource") {
        val resource = ResourceId(value = "quest")
        val keys =
            listOf(
                ContentFindings(resource),
                DynamicOf(resource),
                FitOf(resource),
                FormulasOf(resource),
                HoldsContent(resource),
                LinkFitOf(resource),
                NamedAs(resource),
                OwnerChain(resource),
                OwnerOf(resource),
                OwnersOf(resource),
                StructureOf(resource),
                TypeValueOf(resource),
                Fact(InputIdentity.Resource(resource)),
                Fact(InputIdentity.Existence(resource)),
            )

        keys.map { it.hashCode() }.distinct() shouldHaveSize keys.size
    }
}

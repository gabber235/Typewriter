package com.typewritermc.realm.formula

import com.typewritermc.authoring.edit.isWithin
import com.typewritermc.realm.edit.everyNodeRelation
import com.typewritermc.realm.edit.misplacedLinkConfig
import com.typewritermc.realm.edit.misplacedLinks
import com.typewritermc.realm.edit.node
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.settle
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldNotBeEmpty
import io.kotest.property.checkAll
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

val LinkPlacePropertyTest by testSuite {
    test("a link at a place its holder's type does not declare is the holder's shape problem there, and never a link fit problem") {
        val target = ResourceId(value = "target")
        checkAll(misplacedLinkConfig, misplacedLinks(target)) { cases ->
            val holders = cases.mapIndexed { index, case -> ResourceId(value = "holder-$index") to case }
            RealmFixture.of(everyNodeRelation, holders.associate { (id, case) -> id to case.record } + (target to node())).use { realm ->
                realm.settle()
                holders.forEach { (holder, case) ->
                    val at = ValueLocation(resource = holder, path = case.at)
                    val errors = realm.errorsOn(holder)
                    withClue("a link at ${case.at} found ${errors.map { it.code to it.primary }}") {
                        errors.filter { error -> error.primary?.let { at.isWithin(it) } == true }.shouldNotBeEmpty()
                        errors
                            .filter {
                                it.primary == at &&
                                    it.code in setOf("endpoint_binding_cardinality_mismatch", "binding_target_type_mismatch")
                            }.shouldBeEmpty()
                    }
                }
            }
        }
    }
}

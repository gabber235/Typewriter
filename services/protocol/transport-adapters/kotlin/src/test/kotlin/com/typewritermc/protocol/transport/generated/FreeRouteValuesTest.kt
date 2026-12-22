package com.typewritermc.protocol.transport.generated

import com.typewritermc.protocol.transport.RealmRouteScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val FreeRouteValuesTest by testSuite {
    test("a dotted engine identity addresses one inbox and parses back to the same engine") {
        val scope = RealmRouteScope("organization", "realm")
        val contract = scope.engineChanged("local.realm")
        val engine = EngineChangedAddress(scope, "local.realm")
        val subject = contract.address.render(engine)
        subject.value shouldBe "service.from.realm.organization.organization.realm.engine.vbG9jYWwucmVhbG0.changed"
        contract.address.match(subject) shouldBe engine
        contract.address.subscriptionPattern.value shouldBe subject.value
    }
}

package com.typewritermc.protocol.transport.generated

import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.protocol.transport.testing.answered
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

    test("an engine hears every service of its realm in its own inbox, and answers each only where that service listens") {
        val realm = RealmRouteScope("organization", "realm")
        val inbox = realm.engineEvent("engine_two")
        val sender = EngineEventAddress(RealmServiceRouteScope("organization", "realm", "engine_one"), "engine_two")
        val subject =
            sender.scope
                .engineEvent("engine_two")
                .request.address
                .render(sender)

        inbox.request.address.subscriptionPattern.value shouldBe
            "service.to.realm.organization.organization.realm.engine.vZW5naW5lX3R3bw.event.service.*"
        subject.value shouldBe "service.to.realm.organization.organization.realm.engine.vZW5naW5lX3R3bw.event.service.engine_one"
        inbox.request.address.match(subject) shouldBe sender
        inbox.replyAddresses.answered(sender, "_INBOX.engine_one.reply", "_INBOX.engine_three.reply") shouldBe
            listOf("_INBOX.engine_one.reply")
    }

    test("an engine takes actions on a subject that no service may name itself in") {
        val realm = RealmRouteScope("organization", "realm")

        realm
            .engineAction("engine_two")
            .request.address.subscriptionPattern.value shouldBe
            "service.from.realm.organization.organization.realm.engine.vZW5naW5lX3R3bw.action"
    }
}

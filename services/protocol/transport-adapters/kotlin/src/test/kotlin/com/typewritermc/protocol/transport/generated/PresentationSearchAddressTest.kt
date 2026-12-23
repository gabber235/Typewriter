package com.typewritermc.protocol.transport.generated

import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.services.libs.communicator.address.MessageAddress
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe

val PresentationSearchAddressTest by testSuite {
    val realm = RealmRouteScope("organization", "realm")

    fun search(
        user: String,
        search: String,
    ) = EditorPresentationSearchAddress(RealmActorRouteScope("organization", "realm", user), search)

    test("the realm hears every member's searches and answers each on its own address") {
        val contract = realm.editorPresentationSearch
        val requests = contract.initial.request.address
        requests.subscriptionPattern.value shouldBe
            "service.to.realm.organization.organization.realm.user.*.editor.presentation.search.*"

        val asked = search("ada", "first")
        val heard = requests.match(requests.render(asked))

        heard shouldBe asked
        val updates = contract.updates.address
        updates.render(requireNotNull(heard)) shouldBe updates.render(asked)
        updates.render(search("ada", "second")) shouldNotBe updates.render(asked)
        updates.render(search("grace", "first")) shouldNotBe updates.render(asked)
    }

    test("a search request is answered only on an inbox of the member its address names") {
        val replies = realm.editorPresentationSearch.initial.replyAddresses
        replies.admits(search("ada", "first"), MessageAddress.of("_INBOX.ada.session.reply")) shouldBe true
        replies.admits(search("ada", "first"), MessageAddress.of("_INBOX.grace.session.reply")) shouldBe false
    }
}

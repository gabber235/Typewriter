@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.engine.panel

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.boundPath
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.delivery.testing.NameAsked
import com.typewritermc.engine.delivery.testing.NameAskedBindingFactory
import com.typewritermc.engine.delivery.testing.NameAskedDefinition
import com.typewritermc.engine.delivery.testing.NameAskedShape
import com.typewritermc.engine.delivery.testing.exposed
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.EnginePart
import com.typewritermc.events.EventReason
import com.typewritermc.events.fill
import com.typewritermc.events.unavailable
import com.typewritermc.stored.StoredCodec
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.TestScope
import skirout.editor.v1.authoring.AdmissionWindow
import skirout.editor.v1.authoring.FieldEditAsk
import skirout.editor.v1.authoring.FieldEditBasis
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.event.EmitEventRequest
import skirout.editor.v1.event.EmitEventResponse
import skirout.editor.v1.event.EmitRefusal
import skirout.editor.v1.event.EventTarget
import skirout.editor.v1.event.FieldEditOutcome
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.time.Duration.Companion.seconds
import kotlin.time.toJavaDuration
import skirout.editor.v1.event.EventReason as WireReason
import skirout.kernel.v1.session_id.SessionId as WireSessionId

/**
 * Which filled fields the panel's gateway passes on to be saved, on virtual time. The host has no connection to a realm
 * here, so whatever is passed on says that the realm is unavailable. Saving it is proven with a real realm, in the
 * realm's RoutedFieldEditTest.
 */
val FieldEditGatewayTest by testSuite {
    test("a server is asked once for the field its user names, however often they ask, and its value is passed on") {
        val panel = FieldPanel.start(testScope) { asked -> asked.into.fill("Steve") }

        val answers = List(2) { panel.outcome() }

        answers.map { it.failure() } shouldBe List(2) { PASSED_ON }
        panel.asked.map { it.into.location } shouldBe listOf(NAME)
    }

    test("a request whose server was asked before the gateway restarted asks no server again, and only a new ask does") {
        val before = FieldPanel.start(testScope) { asked -> asked.into.fill("Steve") }
        val request = before.edit()
        before.outcome(request).failure() shouldBe PASSED_ON

        val after = before.restarted()

        after.refusal("user", request) shouldBe EmitRefusal.GATEWAY_CHANGED
        after.asked.size shouldBe 1
        after.outcome(after.edit(key = "asked anew")).failure() shouldBe PASSED_ON
        after.asked.size shouldBe 2
    }

    test("a user who lost permission while the server looked for the value saves nothing") {
        var permitted = true
        val panel =
            FieldPanel.start(testScope, permits = { permitted }) { asked ->
                permitted = false
                asked.into.fill("Steve")
            }

        panel.outcome() shouldBe
            FieldEditOutcome.createDenied(code = "not_permitted", message = "The user may not send the event any more.")

        panel.asked.size shouldBe 1
    }

    test("a server that has no value, gives none, fails or fills another field saves nothing and says why") {
        val elsewhere = boundPath<String>(ValueLocation.of(ResourceId(value = "secret"), ValuePath.root.field("name")), TEXT)
        val outcomes =
            listOf<suspend (NameAsked) -> Unit>(
                { it.into.unavailable(EventReason("not_looking", "The player looks at nobody.")) },
                {},
                { asked ->
                    asked.into.fill("Steve")
                    error("broken")
                },
                { asked -> repeat(2) { asked.into.fill("Steve") } },
                { elsewhere.fill("Steve") },
            ).map { rule ->
                FieldPanel.start(testScope, rule = rule).outcome()
            }

        outcomes.first() shouldBe FieldEditOutcome.createUnavailable(code = "not_looking", message = "The player looks at nobody.")
        outcomes.drop(1).map { it.failure() } shouldBe
            listOf("no_value", "rule_failed", "rule_failed", "wrong_field")
    }

    test("an edit needs an event that names a field, one server, and a tab of the user, and no plain click names a field") {
        val panel = FieldPanel.start(testScope) { asked -> asked.into.fill("Steve") }
        val said = CODEC.encode(Said(panel.gateway.player.protagonist, "hello"))

        panel.refusal("user", panel.edit(event = said)) shouldBe invalid("An edit needs an event that names one field.")
        panel.refusal("user", panel.edit(target = EventTarget.EVERY)) shouldBe invalid("One server gives the value of an edit.")
        panel.refusal("intruder", panel.edit()) shouldBe EmitRefusal.UNKNOWN_TAB
        panel.refusal("user", panel.plainClick()) shouldBe invalid("An event that names a field is sent as an edit.")

        panel.asked.size shouldBe 0
    }

    test("an edit for a player no game engine has asks nobody and saves nothing") {
        val panel = FieldPanel.start(testScope) { asked -> asked.into.fill("Steve") }
        val player = panel.gateway.sessions.player()
        val absent = NameAsked(player.protagonist, boundPath(NAME, TEXT))

        panel.gateway.request("user", panel.edit(event = CODEC.encode(absent))) shouldBe EmitEventResponse.NOT_HANDLED

        panel.asked.size shouldBe 0
    }
}

private val TEXT: TypeUse = ScalarKind.TEXT.use

private val CODEC: StoredCodec by lazy {
    val catalog = FixtureCatalog(listOf(NameAskedDefinition), listOf(NameAskedBindingFactory))
    FormulaPublication(saidEntry("start"), catalog = catalog).content().values.run { StoredCodec(this.catalog, bindings) }
}

private val NAME = ValueLocation.of(ResourceId(value = "quest"), ValuePath.root.field("name"))
private val BASIS =
    FieldEditBasis(
        catalog = CatalogGeneration(value = "generation"),
        window = AdmissionWindow(epoch = "epoch", position = 4),
        expectations = listOf(EditExpectation.createValue(at = NAME, expected = DataValue.StringValueWrapper("Quest"))),
    )

/** What the host answers for a value it would have sent to the realm. */
private const val PASSED_ON = "realm_unavailable"

private fun FieldEditOutcome.failure(): String = shouldBeInstanceOf<FieldEditOutcome.FailedWrapper>().value.code

private fun invalid(message: String): EmitRefusal = EmitRefusal.FailedWrapper(WireReason(code = "invalid_request", message = message))

/** A panel and a game engine whose rule answers [NameAsked], which keeps what it was [asked]. */
private class FieldPanel(
    val gateway: GatewayHarness,
    val asked: List<NameAsked>,
) {
    private val event = CODEC.encode(NameAsked(gateway.player.protagonist, boundPath(NAME, TEXT)))
    private val deadline =
        gateway.sessions.store
            .clock()
            .instant()
            .plus(10.seconds.toJavaDuration())

    /** The next run of the panel engine beside the same game engine. */
    suspend fun restarted(): FieldPanel = FieldPanel(gateway.restarted(), asked)

    fun edit(
        event: DataValue = this.event,
        target: EventTarget = EventTarget.SINGLE,
        key: String = "edit",
    ): EmitEventRequest =
        EmitEventRequest.createEdit(
            gateway = gateway.gateway,
            tab = WireSessionId(value = "tab"),
            target = target,
            publication = null,
            deadline = deadline,
            ask = FieldEditAsk(key = key, basis = BASIS, event = event),
        )

    /** The same event sent as any other click. */
    fun plainClick(): EmitEventRequest =
        EmitEventRequest.createEmit(
            gateway = gateway.gateway,
            occurrence = "click",
            tab = WireSessionId(value = "tab"),
            event = event,
            target = EventTarget.SINGLE,
            publication = null,
            deadline = deadline,
        )

    suspend fun outcome(request: EmitEventRequest = edit()): FieldEditOutcome =
        gateway.request("user", request).shouldBeInstanceOf<EmitEventResponse.EditedWrapper>().value

    suspend fun refusal(
        user: String,
        request: EmitEventRequest,
    ): EmitRefusal = gateway.request(user, request).shouldBeInstanceOf<EmitEventResponse.RefusedErrorWrapper>().value

    companion object {
        suspend fun start(
            scope: TestScope,
            permits: () -> Boolean = { true },
            rule: suspend (NameAsked) -> Unit,
        ): FieldPanel {
            val asked = CopyOnWriteArrayList<NameAsked>()
            val shape = NameAskedShape()
            val answering =
                after(NameAsked::class) { event, _ ->
                    asked += event
                    rule(event)
                }
            val parts: List<EnginePart> = listOf(exposed(NameAsked::class) { _, _ -> permits() }, exposed(Said::class), shape)
            val gateway =
                GatewayHarness.start(
                    scope,
                    parts = parts,
                    gameParts = listOf(exposed(NameAsked::class), exposed(Said::class), shape, answering),
                    codec = CODEC,
                    saving = MutableStateFlow(null),
                )
            return FieldPanel(gateway, asked)
        }
    }
}

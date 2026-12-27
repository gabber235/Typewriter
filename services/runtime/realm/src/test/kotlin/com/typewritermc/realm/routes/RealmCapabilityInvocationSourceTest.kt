package com.typewritermc.realm.routes

import com.typewritermc.capability.RealmCapabilityRegistry
import com.typewritermc.realm.catalog.RealmCatalogStore
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.OreServer
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.serve
import com.typewritermc.testing.routes.FixtureCapabilities
import com.typewritermc.testing.routes.FixtureMessage
import com.typewritermc.testing.routes.FixtureMessageDefinition
import com.typewritermc.testing.routes.FixtureOre
import com.typewritermc.testing.routes.FixtureOreDefinition
import com.typewritermc.testing.routes.oreDepthsCapability
import com.typewritermc.testkit.CatalogEncoder
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.capability.CapabilityDefinition
import skirout.editor.v1.capability.CapabilityInvocationRequest
import skirout.editor.v1.capability.CommandResult
import skirout.editor.v1.capability.ComputationResult
import skirout.editor.v1.capability.InvocationId
import skirout.editor.v1.capability.NotificationSeverity
import skirout.editor.v1.capability.PanelInstruction
import skirout.editor.v1.diagnostic.Diagnostic
import skirout.editor.v1.type_catalog.CapabilityId
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue

private fun RealmFixture.depths(said: String): DataValue = encoder.encode(FixtureMessageDefinition.id.use(), FixtureMessage(said))

/** What the fixture's computation finds servers saying of coal, asked from a catalog of [generation]. */
private suspend fun RealmFixture.coalDepths(generation: String = this.generation.value): DataValue =
    RealmCatalogStore().use { catalogs ->
        catalogs.replace(routeFixtureCatalog.incarnation(generation))
        val request =
            CapabilityInvocationRequest(
                invocationId = InvocationId(value = "invocation"),
                generation = CatalogGeneration(value = generation),
                capabilityId = oreDepthsCapability.id,
                payload = encoder.encode(FixtureOreDefinition.id.use(), FixtureOre("coal")),
                expectedResultType = FixtureMessageDefinition.id.use().toTemplate(),
            )
        RealmCapabilityInvocationSource(catalogs, views)
            .computation(request)
            .shouldBeInstanceOf<ComputationResult.SuccessWrapper>()
            .value.value
    }

val RealmCapabilityInvocationSourceTest by testSuite {
    test("a computation returns the value its capability computes") {
        capabilities {
            computation(echo).shouldBeInstanceOf<ComputationResult.SuccessWrapper>().value.value shouldBe
                message("hello")
        }
    }

    test("a computation for another catalog generation is stale and names the current generation") {
        capabilities {
            computation(echo.copy(generation = CatalogGeneration(value = "older")))
                .shouldBeInstanceOf<ComputationResult.StaleGenerationErrorWrapper>()
                .value.actualGeneration.value shouldBe GENERATION
        }
    }

    test("a computation without its expected result type is invalid") {
        capabilities {
            computation(echo.copy(expectedResultType = null))
                .shouldBeInstanceOf<ComputationResult.InvalidErrorWrapper>()
                .value.diagnostics.messages shouldContainExactly listOf("Realm computation result type is required")
        }
    }

    test("a computation addressed to a command capability is invalid") {
        capabilities {
            computation(echo.copy(capabilityId = announce.capabilityId))
                .shouldBeInstanceOf<ComputationResult.InvalidErrorWrapper>()
                .value.diagnostics.messages shouldContainExactly listOf("Realm computation capability is unavailable")
        }
    }

    test("a computation whose capability refuses the author is permission denied with the capability's reason") {
        capabilities {
            computation(echo.copy(payload = message(FixtureCapabilities.DENIED)))
                .shouldBeInstanceOf<ComputationResult.PermissionDeniedErrorWrapper>()
                .value.message shouldBe "Fixture capability denied"
        }
    }

    test("a computation whose capability fails is unavailable with the failure's reason") {
        capabilities {
            computation(echo.copy(payload = message(FixtureCapabilities.BROKEN)))
                .shouldBeInstanceOf<ComputationResult.UnavailableErrorWrapper>()
                .value.diagnostics.messages shouldContainExactly listOf("Fixture capability broke")
        }
    }

    test("a computation while no catalog is installed is unavailable") {
        RealmFixture.core().use { realm ->
            RealmCatalogStore().use { catalogs ->
                RealmCapabilityInvocationSource(catalogs, realm.views)
                    .computation(CapabilityInvocationRequest.partial())
                    .shouldBeInstanceOf<ComputationResult.UnavailableErrorWrapper>()
                    .value.diagnostics.messages shouldContainExactly listOf("Realm catalog is unavailable")
            }
        }
    }

    test("a computation reads what each server last reported of a value, and which ones said nothing of it") {
        RealmFixture.core(catalog = routeFixtureCatalog).use { realm ->
            realm.coalDepths() shouldBe realm.depths("unread")

            realm.serve()
            realm.coalDepths() shouldBe realm.depths("")

            realm.serve(
                OreServer("lobby", mapOf("coal" to 30), connected = false),
                OreServer("arena", null),
                OreServer("mines", mapOf("gold" to 5)),
                OreServer("caves", emptyMap(), lists = false),
                OreServer("dungeons", mapOf("coal" to 50)),
            )
            realm.coalDepths() shouldBe realm.depths("arena null, caves null, dungeons 50, lobby 30, mines null")
        }
    }

    test("a computation of another catalog than the realm's content knows nothing of the servers") {
        RealmFixture.core(catalog = routeFixtureCatalog).use { realm ->
            realm.serve(OreServer("dungeons", mapOf("coal" to 50)))

            realm.coalDepths(generation = "later") shouldBe realm.depths("unread")
        }
    }

    test("a command returns the instructions its capability sends the panel") {
        capabilities {
            command(announce).shouldBeInstanceOf<CommandResult.SuccessWrapper>().value.instructions shouldContainExactly
                listOf(PanelInstruction.createNotify(severity = NotificationSeverity.SUCCESS, message = "hello"))
        }
    }

    test("a command for another catalog generation is stale and names the current generation") {
        capabilities {
            command(announce.copy(generation = CatalogGeneration(value = "older")))
                .shouldBeInstanceOf<CommandResult.StaleGenerationErrorWrapper>()
                .value.actualGeneration.value shouldBe GENERATION
        }
    }

    test("a command that expects a result type is invalid") {
        capabilities {
            command(announce.copy(expectedResultType = echo.expectedResultType))
                .shouldBeInstanceOf<CommandResult.InvalidErrorWrapper>()
                .value.diagnostics.messages shouldContainExactly listOf("Realm command result type must be absent")
        }
    }

    test("a command without a payload is invalid") {
        capabilities {
            command(announce.copy(payload = DataValue.UNKNOWN))
                .shouldBeInstanceOf<CommandResult.InvalidErrorWrapper>()
                .value.diagnostics.messages shouldContainExactly listOf("Capability payload is missing")
        }
    }

    test("a command whose capability refuses the author is permission denied with the capability's reason") {
        capabilities {
            command(announce.copy(payload = message(FixtureCapabilities.DENIED)))
                .shouldBeInstanceOf<CommandResult.PermissionDeniedErrorWrapper>()
                .value.message shouldBe "Fixture capability denied"
        }
    }

    test("a command whose capability fails is unavailable with the failure's reason") {
        capabilities {
            command(announce.copy(payload = message(FixtureCapabilities.BROKEN)))
                .shouldBeInstanceOf<CommandResult.UnavailableErrorWrapper>()
                .value.diagnostics.messages shouldContainExactly listOf("Fixture capability broke")
        }
    }
}

package com.typewritermc.testing.gamebridge

import com.typewritermc.engine.runtime.EngineContentDeliveryHealth
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import skirout.editor.v1.type_catalog.PublicationId
import java.nio.file.Files
import kotlin.io.path.exists
import kotlin.io.path.readLines

val AppliedPublicationLogTest by testSuite {
    test("each publication the engine applied is a line of the log once, and a failure or a wait adds none") {
        runTest {
            val file = Files.createTempDirectory("game-bridge").resolve("engine/applied-publications")
            val health = MutableStateFlow<EngineContentDeliveryHealth>(EngineContentDeliveryHealth.Watching)
            val following = AppliedPublicationLog(file).follow(health, backgroundScope)
            runCurrent()
            file.exists() shouldBe false

            health.value = EngineContentDeliveryHealth.Active(PublicationId(value = "first"))
            runCurrent()
            health.value = EngineContentDeliveryHealth.Failed("the Realm is unreachable")
            runCurrent()
            health.value = EngineContentDeliveryHealth.Active(PublicationId(value = "first"))
            runCurrent()
            health.value = EngineContentDeliveryHealth.Active(PublicationId(value = "second"))
            runCurrent()

            file.readLines() shouldContainExactly listOf("first", "second")
            following.cancel()
        }
    }
}

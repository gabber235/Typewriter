package com.typewritermc.services.libs.registrar.koin

import com.typewritermc.services.libs.http.core.HttpError
import com.typewritermc.services.libs.http.core.HttpResult
import com.typewritermc.services.libs.http.core.HttpTransport
import com.typewritermc.services.libs.registrar.CredentialStorage
import com.typewritermc.services.libs.registrar.OAuthClient
import com.typewritermc.services.libs.registrar.RegistrarConfiguration
import com.typewritermc.services.libs.registrar.ServiceIo
import com.typewritermc.services.libs.registrar.ServiceRole
import com.typewritermc.services.libs.registrar.testing.FakeCredentialStorage
import com.typewritermc.services.libs.telemetry.ServiceTelemetry
import com.typewritermc.services.libs.telemetry.serviceTelemetry
import com.typewritermc.services.libs.utils.CoroutineDelayScheduler
import com.typewritermc.services.libs.utils.RetryPolicy
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.types.shouldBeSameInstanceAs
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.koin.dsl.koinApplication
import org.koin.dsl.module
import java.net.URI
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TestTimeSource

val RegistrarKoinModuleTest by testSuite {
    test("the registrar's HTTP goes through the transport its caller hands it") {
        val http = HttpTransport { HttpResult.Failure(HttpError.Unavailable) }
        val telemetry = OpenTelemetry.noop()
        val scope = CoroutineScope(SupervisorJob())
        val application =
            koinApplication {
                modules(
                    module {
                        single<OpenTelemetry> { telemetry }
                        single<ServiceTelemetry> { telemetry.serviceTelemetry("registrar-test") }
                        single<CredentialStorage> { FakeCredentialStorage() }
                    },
                    registrarModule(
                        RegistrarConfiguration(
                            identityIssueUri = URI("https://api.example.test/service/identity/issue"),
                            sentinelCredentialsUri = URI("https://api.example.test/auth/sentinel"),
                            oauth =
                                OAuthClient(
                                    URI("https://auth.example.test/application/o/token/"),
                                    "typewriter-services",
                                    setOf("openid"),
                                ),
                            natsServerUri = URI("nats://nats.example.test:4222"),
                            role = ServiceRole.Custom("realm", "1.0.0"),
                        ),
                        scope,
                        RetryPolicy.fixed(1.seconds),
                        CoroutineDelayScheduler,
                        TestTimeSource(),
                        ServiceIo(http, { it }, Dispatchers.Unconfined),
                    ),
                )
            }
        application.koin.get<HttpTransport>() shouldBeSameInstanceAs http
        scope.cancel()
        application.close()
    }
}

package com.typewritermc.realm.storage

import com.typewritermc.services.libs.telemetry.ErrorSlug
import com.typewritermc.services.libs.telemetry.ServiceTelemetry
import com.typewritermc.services.libs.telemetry.SluggedException
import com.typewritermc.services.libs.telemetry.mainSpan
import com.typewritermc.services.libs.utils.RetryPolicy
import kotlinx.coroutines.delay

/** Tries work of the realm again until it is done, waiting longer after each failure and reporting every one. */
internal class Retries(
    private val telemetry: ServiceTelemetry,
    private val policy: RetryPolicy,
) {
    /** Returns once [work] finished without a failure. Each try is a span [name], and a failed one is reported as [slug]. */
    suspend fun until(
        name: String,
        slug: String,
        work: suspend () -> Unit,
    ) {
        var retry = 0L
        while (true) {
            try {
                telemetry.mainSpan(name = name, unhandledFailureSlug = ErrorSlug.of(slug)) { work() }
                return
            } catch (_: SluggedException) {
                // The span recorded the failure; mainSpan rethrows ordinary failures as SluggedException only.
                delay(policy.delayFor(retry++, 0.5))
            }
        }
    }
}

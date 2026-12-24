package com.typewritermc.realm.session

import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.protocol.transport.generated.ObservationsBucket
import com.typewritermc.protocol.transport.generated.SessionsBucket
import com.typewritermc.services.libs.communicator.kv.KeyValueBucket
import com.typewritermc.services.libs.communicator.kv.KeyValueBucketDeclaration
import com.typewritermc.services.libs.communicator.kv.KeyValueOpen
import com.typewritermc.services.libs.telemetry.ErrorSlug
import com.typewritermc.services.libs.telemetry.ServiceTelemetry
import com.typewritermc.services.libs.telemetry.SluggedException
import com.typewritermc.services.libs.telemetry.mainSpan
import com.typewritermc.services.libs.utils.RetryPolicy
import kotlinx.coroutines.delay

/**
 * Creates the buckets the Realm's engines keep their sessions and observations in through each messaging session, since
 * only the Realm's coordinator may create them. Engines tolerate a missing bucket and write once it exists, so creation runs beside the routes
 * and never delays them; a failed attempt is reported and retried for as long as the session stays current. Its
 * retries wait on their own and never take a turn of the Realm's route retries.
 */
internal class RealmBuckets(
    private val realmId: String,
    private val telemetry: ServiceTelemetry,
    private val retryPolicy: RetryPolicy,
    private val admissions: SessionAdmissions,
) {
    suspend fun ensure(session: HostedMessagingSession) {
        var retry = 0L
        while (true) {
            try {
                telemetry.mainSpan(
                    name = "realm.buckets.ensure",
                    unhandledFailureSlug = ErrorSlug.of("realm-buckets-failed"),
                ) {
                    session.create(ObservationsBucket.declaration(realmId))
                    admissions.follow(session.create(SessionsBucket.declaration(realmId)))
                }
                return
            } catch (_: SluggedException) {
                // The span recorded the failure; mainSpan rethrows ordinary failures as SluggedException only.
                delay(retryPolicy.delayFor(retry++, 0.5))
            }
        }
    }

    private suspend fun HostedMessagingSession.create(bucket: KeyValueBucketDeclaration): KeyValueBucket =
        when (val opened = buckets.ensure(bucket)) {
            is KeyValueOpen.Opened -> opened.bucket
            is KeyValueOpen.Failed -> throw IllegalStateException("The bucket ${bucket.name} could not be created", opened.cause)
            KeyValueOpen.Missing -> error("The bucket ${bucket.name} is missing after it was created")
        }
}

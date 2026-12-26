package com.typewritermc.realm.session

import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.protocol.transport.generated.ObservationsBucket
import com.typewritermc.protocol.transport.generated.SessionsBucket
import com.typewritermc.realm.storage.Retries
import com.typewritermc.services.libs.communicator.kv.KeyValueBucket
import com.typewritermc.services.libs.communicator.kv.KeyValueBucketDeclaration
import com.typewritermc.services.libs.communicator.kv.KeyValueOpen

/**
 * Creates the buckets the Realm's engines keep their sessions and observations in through each messaging session, since
 * only the Realm's coordinator may create them. Engines tolerate a missing bucket and write once it exists, so creation runs beside the routes
 * and never delays them; a failed attempt is reported and retried for as long as the session stays current. Its
 * retries wait on their own and never take a turn of the Realm's route retries.
 */
internal class RealmBuckets(
    private val realmId: String,
    private val retries: Retries,
    private val admissions: SessionAdmissions,
) {
    suspend fun ensure(session: HostedMessagingSession) {
        retries.until("realm.buckets.ensure", "realm-buckets-failed") {
            session.create(ObservationsBucket.declaration(realmId))
            admissions.follow(session.create(SessionsBucket.declaration(realmId)))
        }
    }

    private suspend fun HostedMessagingSession.create(bucket: KeyValueBucketDeclaration): KeyValueBucket =
        when (val opened = buckets.ensure(bucket)) {
            is KeyValueOpen.Opened -> opened.bucket
            is KeyValueOpen.Failed -> throw IllegalStateException("The bucket ${bucket.name} could not be created", opened.cause)
            KeyValueOpen.Missing -> error("The bucket ${bucket.name} is missing after it was created")
        }
}

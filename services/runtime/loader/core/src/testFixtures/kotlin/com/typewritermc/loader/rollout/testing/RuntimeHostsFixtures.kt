package com.typewritermc.loader.rollout.testing

import com.typewritermc.loader.api.artifact.SharedArtifactAccess
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkSource
import com.typewritermc.loader.artifact.testing.REALM
import com.typewritermc.loader.rollout.SessionRuntimeHosts
import com.typewritermc.loader.rollout.realmSharedArtifacts
import com.typewritermc.loader.work.HostWork
import io.opentelemetry.api.OpenTelemetry
import kotlin.time.Duration.Companion.seconds

/** The runtime views of a host that is no Realm host, counting in [work]; it reads [REALM] over each view's session. */
internal fun gameRuntimeHosts(work: InFlightWork = InFlightWork()) =
    SessionRuntimeHosts(
        HostWork(work, 10.seconds),
        realmSharedArtifacts(REALM, realmHost = false) { _, _ -> error("Only a Realm host reads its own store.") },
        OpenTelemetry.noop(),
        null,
    )

/** The runtime views of [REALM]'s host, counting in [work]; it reads the artifacts [stored] keeps for the reading work. */
internal fun realmRuntimeHosts(
    work: InFlightWork,
    stored: (WorkSource) -> SharedArtifactAccess,
) = SessionRuntimeHosts(
    HostWork(work, 10.seconds),
    realmSharedArtifacts(REALM, realmHost = true) { _, reading -> stored(reading) },
    OpenTelemetry.noop(),
    null,
)

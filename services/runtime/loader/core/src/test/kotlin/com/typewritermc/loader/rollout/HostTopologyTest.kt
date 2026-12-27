package com.typewritermc.loader.rollout

import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.ArtifactRequirement
import com.typewritermc.imprint.VersionConstraint
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.deployment.PrimaryEngineTarget
import com.typewritermc.loader.deployment.RealmLoaderIntent
import com.typewritermc.loader.testing.desired
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

private fun hosting(realm: String) =
    ArtifactHostAssignment(
        realmId = RealmId(realm),
        roles = setOf(RuntimePlacement.REALM, RuntimePlacement.PANEL_ENGINE),
        primaryEngine = PrimaryEngineTarget(ArtifactId("typewritermc:paper"), VersionConstraint("^1")),
        intent = RealmLoaderIntent(ArtifactRequirement(ArtifactId("typewritermc:panel"), VersionConstraint("^1"))),
    )

private fun engines(
    revision: Long,
    vararg ids: String,
    realm: String = "quests",
) = RealmEngines(RealmId(realm), revision, ids.associateWith { ListedEngine("other", it) })

val HostTopologyTest by testSuite {
    test("a list of engines that arrives late does not bring an engine back that left") {
        val left = HostTopology(desired(1, hosting("quests")), engines(3))

        val late = HostTopology(desired(1, hosting("quests")), engines(2, "survival")).after(left)

        late shouldBe left
    }

    test("an older assignment that arrives late with a newer list of engines changes only the list") {
        val current = HostTopology(desired(2, hosting("quests")), engines(3))
        val newer = engines(4, "survival")

        HostTopology(desired(1, hosting("quests")), newer).after(current) shouldBe current.copy(engines = newer)
    }

    test("another Realm starts with its own list, whatever its revision") {
        val before = HostTopology(desired(1, hosting("quests")), engines(9, "survival"))
        val moved = HostTopology(desired(2, hosting("arena")), engines(1, realm = "arena"))

        moved.after(before) shouldBe moved
    }

    test("a host that runs no Realm any more knows no engines") {
        val before = HostTopology(desired(1, hosting("quests")), engines(9, "survival"))
        val removed = HostTopology(desired(2, null), null)

        removed.after(before) shouldBe removed
    }
}

pluginManagement {
    includeBuild("build-logic")
    includeBuild("imprint")

    repositories {
        gradlePluginPortal()
        mavenCentral()
        google()
        maven("https://maven.fabricmc.net/") { name = "Fabric" }
    }
}

plugins {
    id("com.typewritermc.settings-conventions")
}

rootProject.name = "services"

// natskt is built from Typewriter's fork, pinned by the git tag the nats version names.
sourceControl {
    gitRepository(uri("https://github.com/gabber235/nats.kt.git")) {
        producesModule("io.github.n-hass:natskt-core")
        producesModule("io.github.n-hass:natskt-jetstream")
    }
}

includeBuild("imprint")

val allowedNestedBuilds =
    setOf(
        file("build-logic/settings.gradle.kts").canonicalFile,
        file("imprint/settings.gradle.kts").canonicalFile,
    )
val unexpectedNestedBuilds =
    settingsDir
        .walkTopDown()
        // Build output is not a project source: TestKit runs keep copies of their settings scripts there.
        .onEnter { it.name != "build" && it.name != ".gradle" }
        .filter { it.name == "settings.gradle.kts" && it.parentFile != settingsDir }
        .map(File::getCanonicalFile)
        .filterNot(allowedNestedBuilds::contains)
        .toList()
check(unexpectedNestedBuilds.isEmpty()) {
    "Normal service projects must belong to the services build. Unexpected roots: ${unexpectedNestedBuilds.joinToString()}."
}

fun includeProject(name: String, directory: String) {
    include(":$name")
    project(":$name").projectDir = file(directory)
}

includeProject("failures", "platform/failures")
includeProject("internal-utils", "platform/internal-utils")
includeProject("protocol", "protocol")
includeProject("protocol-transport", "protocol/transport-adapters/kotlin")
includeProject("typewriter-contracts", "sdk/typewriter-contracts")
includeProject("typewriter-api", "sdk/typewriter-api")
includeProject("typewriter-codegen", "sdk/typewriter-codegen")
includeProject("service-sdk", "sdk/service-sdk")

includeProject("telemetry", "platform/telemetry")
includeProject("messaging", "platform/messaging")
includeProject("file-transfer", "platform/file-transfer")

includeProject("loader-distribution", "runtime/loader/distribution")
includeProject("loader-api", "runtime/loader/api")
includeProject("loader-core", "runtime/loader/core")
includeProject("loader-standalone", "runtime/loader/standalone")
includeProject("loader-paper", "runtime/loader/paper")
includeProject("engine-api", "runtime/engine/api")
includeProject("engine-core", "runtime/engine/core")
includeProject("minecraft-schema", "runtime/engine/capabilities/minecraft-schema")
includeProject("engine-minecraft", "runtime/engine/capabilities/minecraft")
includeProject("engine-conformance-base", "runtime/engine/capabilities/conformance-base")
includeProject("engine-conformance-composite", "runtime/engine/capabilities/conformance-composite")
includeProject("engine-panel", "runtime/engine/runtimes/panel")
includeProject("engine-paper", "runtime/engine/runtimes/paper")
includeProject("engine-conformance", "runtime/engine/runtimes/conformance")
includeProject("formula", "runtime/formula")
includeProject("authoring", "runtime/authoring")
includeProject("realm", "runtime/realm")
includeProject("basic-extension", "extensions/basic")
includeProject("conformance-extension", "extensions/conformance")

includeProject("typewriter-test-kit", "testing/typewriter-test-kit")
includeProject("realm-route-fixtures", "testing/realm-route-fixtures")
includeProject("example-realm", "testing/example-realm")
includeProject("game-bridge", "testing/game-bridge")
// Only `cargo xtask e2e oldest-paper` asks for it, so `check` never builds it.
if (providers.gradleProperty("typewriter.oldestPaper").orNull == "true") includeProject("oldest-paper", "testing/oldest-paper")

includeProject("playtest", "playtest/framework")
includeProject("playtest-wire", "playtest/wire")
includeProject("playtest-launch", "playtest/launch")
includeProject("playtest-paper", "playtest/paper")
includeProject("playtest-plugin", "playtest/plugin")
includeProject("playtest-client", "playtest/client")
includeProject("playtest-pool", "playtest/pool")
includeProject("playtest-sibling", "playtest/sibling")

import com.typewritermc.buildlogic.publishInto
import org.gradle.api.tasks.bundling.Jar

plugins {
    base
}

val internalPlatformProjects =
    listOf(
        ":messaging",
        ":file-transfer",
        ":telemetry",
    )

internalPlatformProjects.map(::project).forEach { it.version = "1000.0.0" }

val loaderProjects =
    listOf(
        ":loader-api",
        ":loader-core",
        ":loader-standalone",
        ":loader-paper",
        ":loader-distribution",
    )

loaderProjects.map(::project).forEach { it.version = "1000.0.0" }

subprojects.forEach { serviceProject ->
    serviceProject.pluginManager.withPlugin("com.typewritermc.imprint") {
        serviceProject.dependencies.add(
            "imprintProcessors",
            serviceProject.dependencyFactory.createProjectDependency(":typewriter-codegen"),
        )
    }
}

tasks.register("lint") {
    group = "verification"
    dependsOn(subprojects.map { project -> project.tasks.named { it == "lint" } })
    dependsOn(gradle.includedBuild("imprint").task(":lint"))
}

// One `./gradlew check` covers the imprint build too, including its ktlint checks, and the tests of the build itself.
tasks.named("check") {
    dependsOn(subprojects.map { "${it.path}:check" })
    dependsOn(gradle.includedBuild("imprint").task(":check"))
    dependsOn(gradle.includedBuild("build-logic").task(":test"))
}

tasks.register("ktlintCheck") {
    group = "verification"
    description = "Runs Kotlin formatting checks for every service project."
    dependsOn(subprojects.map { "${it.path}:ktlintCheck" })
}

val artifactInboxRoot =
    layout.projectDirectory
        .dir(providers.gradleProperty("typewriterArtifactInbox"))
        .orElse(layout.buildDirectory.dir("development/artifacts/inbox"))
// The tasks below keep a local name for it: the configuration cache restores their actions without this script.
val manualArtifactTarget = artifactInboxRoot.map { it.dir("manual").asFile }

tasks.register("assembleDevelopmentArtifacts") {
    val developmentArtifactTasks =
        listOf(
            project(":realm").tasks.named<Jar>("shadowJar"),
            project(":engine-paper").tasks.named<Jar>("shadowJar"),
            project(":engine-panel").tasks.named<Jar>("shadowJar"),
            project(":basic-extension").tasks.named<Jar>("jar"),
            project(":conformance-extension").tasks.named<Jar>("jar"),
        )
    val developmentArtifactFiles = developmentArtifactTasks.map { it.flatMap(Jar::getArchiveFile) }
    val publishedArtifactFiles =
        developmentArtifactFiles.map { artifact ->
            manualArtifactTarget.map { target -> target.resolve(artifact.get().asFile.name) }
        }

    group = "typewriter"
    description = "Builds development artifacts and publishes complete JARs into an artifact inbox."
    dependsOn(developmentArtifactTasks)
    inputs.files(developmentArtifactFiles)
    outputs.files(publishedArtifactFiles)
    val target = manualArtifactTarget
    doLast { publishInto(target.get(), developmentArtifactFiles.map { it.get().asFile }) }
}

// The test only extensions only the game stack's Realm host deploys: `cargo xtask e2e game` runs this into that host's
// inbox before the host starts, so no other stack or Paper ever runs them.
tasks.register("installGameExtensions") {
    val gameExtensionTasks = listOf(project(":game-bridge").tasks.named<Jar>("jar"))
    val gameExtensionFiles = gameExtensionTasks.map { it.flatMap(Jar::getArchiveFile) }

    group = "typewriter"
    description = "Publishes the test only extensions of the game stack into an artifact inbox."
    dependsOn(gameExtensionTasks)
    inputs.files(gameExtensionFiles)
    val target = manualArtifactTarget
    doLast { publishInto(target.get(), gameExtensionFiles.map { it.get().asFile }) }
}

// The test only extension of `cargo xtask e2e oldest-paper`, whose module is in the build only when that suite asks for it.
if (findProject(":oldest-paper") != null) {
    tasks.register("installOldestPaperExtension") {
        val extensionJar = project(":oldest-paper").tasks.named<Jar>("jar")
        val extensionFile = extensionJar.flatMap(Jar::getArchiveFile)

        group = "typewriter"
        description = "Publishes the test only extension of the oldest Paper's stack into an artifact inbox."
        dependsOn(extensionJar)
        inputs.files(extensionFile)
        val target = manualArtifactTarget
        doLast { publishInto(target.get(), listOf(extensionFile.get().asFile)) }
    }
}

import com.typewritermc.buildlogic.generateItemSources
import com.typewritermc.buildlogic.realmDatabaseCredentials
import xyz.jpenilla.runpaper.task.RunServer
import java.nio.file.Files
import java.nio.file.StandardCopyOption

plugins {
    id("com.typewritermc.basic-conventions")
    id("com.typewritermc.imprint")
    id("xyz.jpenilla.run-paper")
    id("com.typewritermc.game-test")
    `java-test-fixtures`
}

generateItemSources("adapters")

val loaderPlugin =
    configurations.create("loaderPlugin") {
        isTransitive = false
    }

val paperRunDirectory = rootProject.layout.projectDirectory.dir("./build/development/paper")
val paperManualInbox = paperRunDirectory.dir("plugins/Typewriter/artifacts/inbox/manual")
val assembleDevelopmentArtifacts = rootProject.tasks.named("assembleDevelopmentArtifacts")
val stagedPaperArtifactFiles =
    assembleDevelopmentArtifacts.map { task ->
        task.outputs.files.map { artifact -> paperManualInbox.file(artifact.name) }
    }
val stagePaperArtifacts =
    tasks.register("stagePaperArtifacts") {
        group = "typewriter"
        description = "Stages canonical artifacts in the local Paper loader inbox."
        dependsOn(assembleDevelopmentArtifacts)
        inputs.files(assembleDevelopmentArtifacts.map { it.outputs.files })
        outputs.files(stagedPaperArtifactFiles)
        doLast {
            val target = paperManualInbox.asFile.also(File::mkdirs)
            assembleDevelopmentArtifacts.get().outputs.files.forEach { source ->
                val temporary = target.resolve(".${source.name}.partial")
                source.copyTo(temporary, overwrite = true)
                Files.move(
                    temporary.toPath(),
                    target.resolve(source.name).toPath(),
                    StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING,
                )
            }
        }
    }

// The module targets Java 21 and runs on Paper's Java 25. Paper publishes its API for Java 25 only, so compilation
// asks for libraries that run on Java 25; every other library on the classpath runs on 21 and so on 25 as well. The
// game requirements compile against the module's classes, Paper's API among them, and see the test fixtures and
// their Paper API. The unit tests load Paper's classes, so they run on Java 25 like the server.
listOf(
    "compileClasspath",
    "gameTestCompileClasspath",
    "gameTestRuntimeClasspath",
    "testFixturesCompileClasspath",
    "testCompileClasspath",
    "testRuntimeClasspath",
).forEach { classpath ->
    configurations.named(classpath) {
        attributes.attribute(TargetJvmVersion.TARGET_JVM_VERSION_ATTRIBUTE, 25)
    }
}
tasks.test {
    javaLauncher.set(javaToolchains.launcherFor { languageVersion.set(JavaLanguageVersion.of(25)) })
}

repositories {
    maven("https://repo.papermc.io/repository/maven-public/")
}

dependencies {
    // Paper and the loader plugin are present wherever a Paper engine runs; the engine reaches Paper through them.
    compileOnly(libs.paper.api)
    compileOnly(project(":loader-paper"))
    imprintEngineCore(project(":engine-core"))
    imprintHostApi(project(":loader-api"))
    imprintPlatformApi(project(":typewriter-api"))
    loaderPlugin(project(":loader-distribution"))
    "gameTestImplementation"(project(":playtest"))
    // The content a game requirement owns in the stack's Realm.
    "gameTestImplementation"(testFixtures(project))
    // The event requirements write entries and events of the basic extension: its JAR, since its classes live in its
    // source parts rather than in main, and formulas bound to the definitions they read.
    "gameTestImplementation"(project(":basic-extension")) {
        attributes { attribute(LibraryElements.LIBRARY_ELEMENTS_ATTRIBUTE, objects.named(LibraryElements.JAR)) }
    }
    "gameTestImplementation"(testFixtures(project(":realm")))
    // The Paper fakes the unit tests hand the engine's listeners.
    testFixturesApi(libs.paper.api)
    testFixturesApi(project(":engine-core"))
    testFixturesApi(project(":typewriter-api"))
    testFixturesImplementation(project(":game-bridge")) {
        attributes { attribute(LibraryElements.LIBRARY_ELEMENTS_ATTRIBUTE, objects.named(LibraryElements.JAR)) }
    }
    // The stack author writes and publishes a requirement's content over the Realm's routes, planning its setups with
    // the Realm's own planner over the artifacts the stack's Realm host committed.
    testFixturesApi(project(":playtest"))
    testFixturesImplementation(testFixtures(project(":realm")))
    testFixturesImplementation(project(":loader-core"))
    testFixturesImplementation("com.typewritermc:imprint-archive")
    testFixturesImplementation(project(":messaging"))
    testFixturesImplementation(project(":protocol-transport"))
    testFixturesImplementation(project(":telemetry"))
    // The unit tests check what an attempt writes on a Realm without the network.
    testImplementation(testFixtures(project(":realm")))
    // Who the event sources of the basic extension say caused an event, on Paper's own events.
    testImplementation(project(":basic-extension")) {
        attributes { attribute(LibraryElements.LIBRARY_ELEMENTS_ATTRIBUTE, objects.named(LibraryElements.JAR)) }
    }
    // One value of every item component, which must survive every release.
    testImplementation(testFixtures(project(":engine-minecraft")))
}

// The game Paper runs the Typewriter loader against the stack `cargo xtask e2e game` runs the game
// suite in, which publishes these values in the suite's environment. The loader writes its
// registration token where the stack's engine binder waits for it. The binder binds the loader as the
// Paper engine of the stack's Realm and marks it active once the backend reports that engine active,
// which the operator's topology shows too; no player joins before. What the engine stores goes where the
// stack says, which is in memory when the machine can: a shared disk that hangs would hold up the scenarios.
gamePaper {
    pluginJars.from(loaderPlugin)
    environment.put("TYPEWRITER_CONFIG_FILE", fromRun("TYPEWRITER_CONFIG_FILE"))
    environment.put("TYPEWRITER_REGISTRATION_TOKEN_FILE", "${fromRun("STACK_GAME_ENGINE")}/registration-token")
    environment.put("TYPEWRITER_STORED_VALUES_FILE", "${fromRun("STACK_GAME_ENGINE")}/stored-values")
    links.put("plugins/Typewriter/runtime", fromRun("STACK_GAME_RUNTIME"))
    awaits.put("the backend to report Typewriter's engine on this Paper active", "${fromRun("STACK_GAME_ENGINE")}/active")
}

runPaper {
    disablePluginJarDetection()
}

private fun RunServer.configurePaperRuntime(configurationFile: String) {
    minecraftVersion(libs.versions.minecraft.get())
    build(
        libs.versions.paper.build
            .get()
            .toInt(),
    )
    javaLauncher.set(
        javaToolchains.launcherFor {
            languageVersion.set(JavaLanguageVersion.of(25))
        },
    )
    runDirectory.set(paperRunDirectory)
    pluginJars.from(loaderPlugin)
    dependsOn(stagePaperArtifacts)
    environment(
        "TYPEWRITER_CONFIG_FILE",
        rootProject.layout.projectDirectory
            .file("runtime/config/$configurationFile")
            .asFile.absolutePath,
    )
}

tasks.runServer {
    configurePaperRuntime("local.properties")
}

private val realmDatabaseCredentials = providers.realmDatabaseCredentials()

tasks.register<RunServer>("runServerKubernetes") {
    group = "run paper"
    description = "Run a Paper server using the local Kubernetes Realm database."
    configurePaperRuntime("local-kubernetes.properties")
    doFirst {
        val credentials = realmDatabaseCredentials.get()
        environment("REALM_DB_USERNAME", credentials.username)
        environment("REALM_DB_PASSWORD", credentials.password)
    }
}

typewriter {
    engine {
        id = "typewritermc:paper"
        version = "1.0.0"
        hostApi = "^1"
        implements {
            capability(project(":engine-minecraft"), version = "1.0.0")
        }
    }
}

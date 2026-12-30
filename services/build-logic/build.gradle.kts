plugins {
    `kotlin-dsl`
    alias(libs.plugins.test.balloon)
}

group = "com.typewritermc.buildlogic"

repositories {
    mavenCentral()
    google()
    gradlePluginPortal()
}

// Runs inside the test processes and not in Gradle: `testing/RecordLines.kt` hands them this source set as a JAR.
val recorder = sourceSets.create("recorder")

dependencies {
    implementation(libs.kotlin.gradle.plugin)
    implementation(libs.ktlint.gradle.plugin)
    implementation(libs.detekt.gradle.plugin)
    implementation(libs.foojay.resolver)
    implementation(libs.test.balloon.gradle.plugin)
    // run-paper keeps one download service for every project, so its classes must load once, from this
    // classpath. Loaded per project, detekt's older kotlinx-serialization on the settings classpath shadows
    // the one run-task needs, and two projects get two incompatible copies of the shared service.
    implementation(libs.run.task.gradle.plugin)
    implementation(libs.jacoco.core)
    "recorderCompileOnly"(libs.junit.platform.launcher)
    "recorderCompileOnly"(variantOf(libs.jacoco.agent) { classifier("runtime") })
    testImplementation(libs.bundles.basic.test)
    // Its classes alone: with its resources, the recorder would start in these tests.
    testImplementation(recorder.output.classesDirs)
}

// The game-test convention's build service starts and stops the game pool. It compiles the playtest
// launch module's source folder in with these plugins, as an included build cannot depend on a project
// of the build it configures: one copy of the pool's command and process handling serves the build and
// the unit tests that prove it.
sourceSets.main { java.srcDir("../playtest/launch/src/main/java") }

val recorderJar =
    tasks.register<Jar>("recorderJar") {
        from(recorder.output)
        archiveFileName = "line-recorder.jar"
        destinationDirectory = layout.buildDirectory.dir("recorder")
    }
tasks.processResources { from(recorderJar) }

// The tests of every module run on Java 21 and up, so the recorder in them has to as well.
tasks.named<JavaCompile>("compileRecorderJava") { options.release = 21 }

tasks.test { useJUnitPlatform() }

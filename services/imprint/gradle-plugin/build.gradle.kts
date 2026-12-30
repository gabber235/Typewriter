plugins {
    id("com.typewritermc.basic-conventions")
    `java-gradle-plugin`
    `java-test-fixtures`
    alias(libs.plugins.kotlin.serialize)
}

dependencies {
    implementation(project(":imprint-archive"))
    implementation(project(":imprint-model"))
    implementation(libs.kotlin.gradle.plugin)
    implementation(libs.kotlin.serialization.gradle.plugin)
    implementation(libs.ksp.gradle.plugin)
    implementation(libs.kotlin.serialize.cbor)
    implementation(libs.semver)
    implementation("com.gradleup.shadow:shadow-gradle-plugin:9.6.1")

    testFixturesApi(gradleTestKit())
}

// The builds the tests run keep their downloads and prepared plugins in one home of their own beside this machine's
// Gradle home. In a folder of the build, every worktree would fetch and prepare them again: over two minutes of tests.
tasks.withType<Test>().configureEach {
    systemProperty("typewriter.testkit", gradle.gradleUserHomeDir.resolve("typewriter-testkit").path)
}

gradlePlugin {
    plugins {
        create("imprint") {
            id = "com.typewritermc.imprint"
            implementationClass = "com.typewritermc.imprint.gradle.ImprintPlugin"
            displayName = "Typewriter Imprint"
            description = "Configures Typewriter engine, engine capability, and extension projects"
        }
    }
}

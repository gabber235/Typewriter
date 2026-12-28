plugins {
    id("com.typewritermc.basic-conventions")
    alias(libs.plugins.ksp)
    `java-library`
    `java-test-fixtures`
}

// The formula language shared by the Realm and the engine: parser, checker, interpreter and the tracked query graph.
dependencies {
    api(project(":typewriter-api"))
    implementation(project(":internal-utils"))
    // Persistent maps: derived tables and folds keep their rows across revisions and forks without copying them.
    implementation(libs.kotlin.collections.immutable)
    testImplementation(project(":typewriter-test-kit"))
    testImplementation(libs.kotlin.serialize.json)
    testImplementation(libs.kotest.property)
    // The tests' code records and providers get real bindings and invocations.
    kspTestFixtures(project(":typewriter-codegen"))
}

ksp {
    arg("typewriter.artifactId", "typewritermc:formula-test")
    arg("typewriter.sourcePart", "test")
}

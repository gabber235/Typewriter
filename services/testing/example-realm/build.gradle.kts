plugins {
    id("com.typewritermc.basic-conventions")
}

// The artifacts a deployed Realm loads, packed as its host stages them.
val realmArtifacts =
    configurations.create("realmArtifacts") {
        isCanBeConsumed = false
        isTransitive = false
        attributes {
            attribute(Usage.USAGE_ATTRIBUTE, objects.named(Usage.JAVA_RUNTIME))
            attribute(LibraryElements.LIBRARY_ELEMENTS_ATTRIBUTE, objects.named(LibraryElements.JAR))
            attribute(TargetJvmVersion.TARGET_JVM_VERSION_ATTRIBUTE, 25)
        }
    }

dependencies {
    realmArtifacts(project(":realm"))
    realmArtifacts(project(":engine-paper"))
    realmArtifacts(project(":engine-panel"))
    realmArtifacts(project(":basic-extension"))

    implementation(testFixtures(project(":realm")))
    implementation("com.typewritermc:imprint-archive")
    // Its classes live in its source parts, so the example is written against its JAR.
    implementation(project(":basic-extension")) {
        attributes { attribute(LibraryElements.LIBRARY_ELEMENTS_ATTRIBUTE, objects.named(LibraryElements.JAR)) }
    }
    implementation(project(":engine-minecraft"))
    implementation(libs.kotlin.coroutines.core)
}

val writeExampleRealm by tasks.registering(JavaExec::class) {
    group = "build"
    description = "Writes the catalog, content and starting values of the example realm as the panel receives them."
    classpath = sourceSets.main.get().runtimeClasspath
    mainClass = "com.typewritermc.testing.example.ExampleRealmWriterKt"
    inputs.files(realmArtifacts)
    args(
        layout.buildDirectory
            .dir("example-realm")
            .get()
            .asFile.absolutePath,
    )
    argumentProviders.add(CommandLineArgumentProvider { realmArtifacts.files.map { it.absolutePath } })
}

tasks.test {
    inputs.files(realmArtifacts)
    jvmArgumentProviders.add(
        CommandLineArgumentProvider { listOf("-Dtypewriter.example.artifacts=${realmArtifacts.asPath}") },
    )
}

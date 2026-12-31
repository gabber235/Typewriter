plugins {
    id("com.typewritermc.basic-conventions")
}

fun artifacts(name: String) =
    configurations.create(name) {
        isCanBeConsumed = false
        isTransitive = false
        attributes {
            attribute(Usage.USAGE_ATTRIBUTE, objects.named(Usage.JAVA_RUNTIME))
            attribute(LibraryElements.LIBRARY_ELEMENTS_ATTRIBUTE, objects.named(LibraryElements.JAR))
            attribute(TargetJvmVersion.TARGET_JVM_VERSION_ATTRIBUTE, 25)
        }
    }

// The artifacts a deployed Realm loads, packed as its host stages them.
val realmArtifacts = artifacts("realmArtifacts")

// What only tests load: kept apart, so its types never stand between those a creator gets.
val conformanceArtifacts = artifacts("conformanceArtifacts")

dependencies {
    realmArtifacts(project(":realm"))
    realmArtifacts(project(":engine-paper"))
    realmArtifacts(project(":engine-panel"))
    realmArtifacts(project(":basic-extension"))
    conformanceArtifacts(project(":conformance-extension"))

    implementation(testFixtures(project(":realm")))
    implementation("com.typewritermc:imprint-archive")
    // Their classes live in their source parts, so the example is written against their JARs.
    for (extension in listOf(":basic-extension", ":conformance-extension")) {
        implementation(project(extension)) {
            attributes { attribute(LibraryElements.LIBRARY_ELEMENTS_ATTRIBUTE, objects.named(LibraryElements.JAR)) }
        }
    }
    implementation(project(":engine-minecraft"))
    implementation(libs.kotlin.coroutines.core)
}

val writeExampleRealm by tasks.registering(JavaExec::class) {
    group = "build"
    description = "Writes the catalog, content and starting values of the example realm as the panel receives them."
    classpath = sourceSets.main.get().runtimeClasspath
    mainClass = "com.typewritermc.testing.example.ExampleRealmWriterKt"
    inputs.files(realmArtifacts, conformanceArtifacts)
    args(
        layout.buildDirectory
            .dir("example-realm")
            .get()
            .asFile.absolutePath,
    )
    val realm: FileCollection = realmArtifacts
    val conformance: FileCollection = conformanceArtifacts
    argumentProviders.add(CommandLineArgumentProvider { listOf(realm.asPath, conformance.asPath) })
}

tasks.test {
    inputs.files(realmArtifacts, conformanceArtifacts)
    val realm: FileCollection = realmArtifacts
    val conformance: FileCollection = conformanceArtifacts
    jvmArgumentProviders.add(
        CommandLineArgumentProvider {
            listOf(
                "-Dtypewriter.example.artifacts=${realm.asPath}",
                "-Dtypewriter.example.conformance=${conformance.asPath}",
            )
        },
    )
}

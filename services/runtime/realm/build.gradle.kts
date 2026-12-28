import java.util.jar.Attributes
import java.util.jar.JarFile

plugins {
    id("com.typewritermc.basic-conventions")
    id("com.typewritermc.imprint")
    alias(libs.plugins.gradle.buildconfig)
    `java-test-fixtures`
}

dependencies {
    implementation(platform(libs.koin.bom))
    implementation(libs.koin.core)
    implementation(libs.kotlin.coroutines.core)
    implementation(libs.logback)
    implementation(project(":internal-utils"))
    implementation(project(":failures"))
    implementation(project(":telemetry"))
    implementation(project(":messaging"))
    implementation(project(":protocol-transport"))
    implementation(project(":file-transfer"))
    imprintHostApi(project(":loader-api"))
    imprintPlatformApi(project(":typewriter-api"))
    implementation(project(":engine-api"))
    implementation(project(":formula"))
    implementation(project(":authoring"))
    implementation(libs.kotlin.collections.immutable)
    implementation(libs.surrealdb.java.sdk)
    implementation(libs.kotlin.serialize.json)

    testFixturesApi(project(":typewriter-test-kit"))
    testFixturesApi(project(":formula"))
    testFixturesApi(project(":authoring"))
    // Realm tests load the engine core artifact the way a deployment lists it, so its core pages are real.
    testFixturesApi(project(":engine-core"))
    testFixturesApi(project(":loader-api"))
    testFixturesApi(testFixtures(project(":messaging")))
    testFixturesApi(testFixtures(project(":file-transfer")))
    testFixturesApi(testFixtures(project(":telemetry")))
    testFixturesApi(testFixtures(project(":internal-utils")))
    testFixturesImplementation(testFixtures(project(":typewriter-contracts")))
    testFixturesApi(libs.kotlin.coroutines.test)
    // The extension JAR itself: the tests load it as an extension artifact, and its classes live in its common part.
    testFixturesApi(project(":realm-route-fixtures")) {
        attributes { attribute(LibraryElements.LIBRARY_ELEMENTS_ATTRIBUTE, objects.named(LibraryElements.JAR)) }
    }
    testFixturesApi(libs.kotest.property)
    testImplementation(testFixtures(project(":engine-core")))
    // A schedule creators use, loaded as an extension artifact, so it needs the JAR as well.
    testImplementation(project(":basic-extension")) {
        attributes { attribute(LibraryElements.LIBRARY_ELEMENTS_ATTRIBUTE, objects.named(LibraryElements.JAR)) }
    }
}

typewriter {
    realm {
        id = "typewritermc:realm"
        version = "1.0.0"
        hostApi = "^1"
    }
}

buildConfig {
    packageName("com.typewritermc.realm")
    useKotlinOutput {
        topLevelConstants = true
        internalVisibility = false
    }
    buildConfigField<String>("REALM_VERSION", provider { "${project.version}" })
    buildConfigField<String>("SURREALDB_SERVER_VERSION", libs.versions.surrealdb.server)
    buildConfigField<String>("SURREALDB_EMBEDDED_VERSION", libs.versions.surrealdb.embedded)
}

val verifyPatchIndex =
    tasks.register("verifyPatchIndex") {
        group = "verification"
        description = "Verifies that the patch index matches the packaged patch files"

        val patchesDirectory = file("src/main/resources/schema/patches")
        val indexFile = patchesDirectory.resolve("_index.txt")
        inputs.dir(patchesDirectory)

        doLast {
            val indexedPatches = indexFile.readLines().map(String::trim).filter(String::isNotEmpty)
            val packagedPatches =
                patchesDirectory
                    .listFiles()
                    .orEmpty()
                    .filter { it.isFile && it.extension == "surql" }
                    .map { it.name }
                    .sorted()

            check(indexedPatches == packagedPatches) {
                "Patch index must list every packaged patch once and in ascending order"
            }
        }
    }

val verifyRealmSchemaIndex =
    tasks.register("verifyRealmSchemaIndex") {
        group = "verification"
        description = "Verifies that the Realm schema index lists every packaged schema resource"

        val schemaDirectory = file("src/main/resources/schema/realm")
        val indexFile = schemaDirectory.resolve("_index.txt")
        inputs.dir(schemaDirectory)

        doLast {
            val indexedResources = indexFile.readLines().map(String::trim).filter(String::isNotEmpty)
            val packagedResources =
                schemaDirectory
                    .walkTopDown()
                    .filter { it.isFile && it.extension == "surql" }
                    .map { it.relativeTo(schemaDirectory).invariantSeparatorsPath }
                    .toSet()

            check(indexedResources.size == indexedResources.distinct().size) {
                "Realm schema index must not contain duplicate resources"
            }
            check(indexedResources.toSet() == packagedResources) {
                "Realm schema index must list every packaged schema resource exactly once"
            }
        }
    }

tasks.processResources {
    dependsOn(verifyPatchIndex, verifyRealmSchemaIndex)
}

// The SDK ships four Android variants that a JVM Realm cannot load. Bundling them exceeds the loader's blob limit.
tasks.named<Jar>("shadowJar") {
    exclude("natives/android_*/libsurrealdb.so")
}

val verifyLoaderManagedArtifact =
    tasks.register("verifyLoaderManagedArtifact") {
        group = "verification"
        description = "Verifies that Realm is packaged only as a loader managed deployment"
        val realmJar = tasks.named<Jar>("shadowJar").flatMap { it.archiveFile }
        dependsOn(realmJar)
        inputs.file(realmJar)

        doLast {
            JarFile(realmJar.get().asFile).use { archive ->
                check(archive.manifest?.mainAttributes?.getValue(Attributes.Name.MAIN_CLASS) == null) {
                    "Realm must not declare a process entry point"
                }
                check(archive.getEntry("com/typewritermc/realm/RealmMain.class") == null) {
                    "Realm must not package a direct main class"
                }
                check(archive.getEntry("com/typewritermc/realm/DefaultRealmRuntimeFactory.class") != null) {
                    "Realm must package its loader managed runtime factory"
                }
            }
        }
    }

tasks.check {
    dependsOn(verifyLoaderManagedArtifact)
}

// The realm measurements check the realm's scale gates on realms of thousands of resources and take minutes, so they run
// on their own (`cargo xtask check realm-scale`) instead of in every test run.
val realmMeasurements =
    listOf(
        "com.typewritermc.realm.formula.SeededRealmMeasurement*",
        "com.typewritermc.realm.edit.LongChainMeasurement*",
    )

tasks.test {
    filter { realmMeasurements.forEach(::excludeTestsMatching) }
}

tasks.register<Test>("realmScaleTest") {
    group = "verification"
    description = "Runs the realm measurements and their scale gates"
    val tests = sourceSets.test.get()
    testClassesDirs = tests.output.classesDirs
    classpath = tests.runtimeClasspath
    filter { realmMeasurements.forEach(::includeTestsMatching) }
    // The 100,000 resource chain keeps about 23 graph results per resource since the graph stopped forgetting results:
    // the test JVM's live heap is 1.56 GB once the chain is opened, and closing it into a cycle adds a finding per member,
    // past the shared 2 GB. Fewer results per resource (a recorded follow-up) should bring this back to the shared heap.
    maxHeapSize = "3g"
}

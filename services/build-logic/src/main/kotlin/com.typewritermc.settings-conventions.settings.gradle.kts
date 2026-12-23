plugins {
    id("org.gradle.toolchains.foojay-resolver-convention")
}

// Find the libs.versions.toml file by traversing up from the settings directory
var current: File? = settings.settingsDir
var catalogFile: File? = null
while (current != null) {
    val searchDir = current!!
    val potential = File(searchDir, "libs.versions.toml")
    if (potential.exists()) {
        catalogFile = potential
        break
    }
    current = searchDir.parentFile
}

val finalCatalogFile = catalogFile
if (finalCatalogFile != null) {
    dependencyResolutionManagement {
        versionCatalogs {
            create("libs") {
                from(files(finalCatalogFile))
            }
        }
    }
}

// Local tests can read fixtures from other builds that Gradle cannot track.
gradle.lifecycle.beforeProject {
    // A lifecycle callback cannot capture the settings script.
    val inCi = providers.environmentVariable("CI").isPresent
    tasks.withType<AbstractTestTask>().configureEach {
        outputs.doNotCacheIf("worktrees share the cache, and tests read files Gradle does not track") { !inCi }
    }
}

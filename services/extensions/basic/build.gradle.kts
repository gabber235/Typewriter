plugins {
    id("com.typewritermc.basic-conventions")
    id("com.typewritermc.imprint")
    alias(libs.plugins.kotlin.serialize)
}

typewriter {
    extension {
        id = "typewritermc:basic"
        version = "1.0.0"

        sourceSet("capabilityMinecraft") {
            capabilities {
                capability(project(":engine-minecraft"), version = "^1")
            }
        }
        sourceSet("enginePaper") {
            engine(project(":engine-paper"), version = "^1")
            includes("capabilityMinecraft")
        }
    }
}

dependencies {
    imprintExtensionApi(project(":typewriter-api"))
    imprintEngineCore(project(":engine-core"))

    // The Paper part's sources listen to Paper's events; Paper provides its API wherever that part runs.
    "enginePaperCompileOnly"(libs.paper.api)

    testImplementation(testFixtures(project(":engine-core")))
}

// Paper publishes its API for Java 25 only, so the Paper part's classpath asks for libraries that run on Java 25; every
// other library runs on 21 and so on 25 as well.
repositories {
    maven("https://repo.papermc.io/repository/maven-public/")
}
configurations.named("enginePaperCompileClasspath") {
    attributes.attribute(TargetJvmVersion.TARGET_JVM_VERSION_ATTRIBUTE, 25)
}

// The game bridge: a test only Typewriter extension that only the game stack's Realm host deploys
// (`installGameExtensions`), so it runs only on the game Paper's engine. It reports which publication that
// engine applied, so a game requirement starts once its content runs there. Reading the engines'
// `ContentDelivery` replaces it once mirrors cross engines (layer 8).
plugins {
    id("com.typewritermc.basic-conventions")
    id("com.typewritermc.imprint")
}

typewriter {
    extension {
        id = "typewritermc:game-bridge"
        version = "1.0.0"

        val playtest = plugin("Playtest") { api(project(":playtest-plugin")) }
        sourceSet("enginePaper") {
            engine(project(":engine-paper"), version = "^1")
            uses(playtest)
        }
    }
}

dependencies {
    imprintExtensionApi(project(":typewriter-api"))
    imprintEngineCore(project(":engine-core"))
    "enginePaperCompileOnly"(libs.paper.api)

    testImplementation(project(":engine-core"))
    testImplementation(testFixtures(project(":engine-core")))
    testImplementation(libs.kotlin.coroutines.test)
}

repositories { maven("https://repo.papermc.io/repository/maven-public/") }
configurations.named("enginePaperCompileClasspath") {
    attributes.attribute(TargetJvmVersion.TARGET_JVM_VERSION_ATTRIBUTE, 25)
}

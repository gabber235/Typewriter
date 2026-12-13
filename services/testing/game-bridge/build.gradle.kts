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

        sourceSet("enginePaper") {
            engine(project(":engine-paper"), version = "^1")
        }
    }
}

dependencies {
    imprintExtensionApi(project(":typewriter-api"))
    imprintEngineCore(project(":engine-core"))

    testImplementation(project(":engine-core"))
    testImplementation(libs.kotlin.coroutines.test)
}

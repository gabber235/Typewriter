// The bridge between Typewriter and the framework's readiness: a Paper plugin, on game Papers of
// Typewriter's own suite only, that holds the Paper's readiness until the loader's first rollout is
// active. It is Java so it brings no Kotlin of its own: Paper gives it the loader's classes from the
// Typewriter plugin and the framework's from the Playtest plugin.
plugins {
    id("com.typewritermc.basic-conventions")
}

// The Playtest plugin and the patched server's jars are Java 25.
kotlin {
    jvmToolchain(25)
}

repositories {
    maven("https://repo.papermc.io/repository/maven-public/")
}

dependencies {
    compileOnly(libs.paper.api)
    compileOnly(project(":loader-api"))
    compileOnly(project(":playtest-plugin"))
}

configurations.consumable("playtestTypewriterPlugin") {
    outgoing.artifact(tasks.jar)
}

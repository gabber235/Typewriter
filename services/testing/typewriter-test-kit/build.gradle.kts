plugins {
    id("com.typewritermc.basic-conventions")
}

dependencies {
    api(project(":typewriter-api"))
    api(libs.kotest.property)
    implementation(libs.kotlin.coroutines.core)
}

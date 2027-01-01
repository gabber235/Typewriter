pluginManagement {
    includeBuild("../build-logic")
}

plugins {
    id("com.typewritermc.settings-conventions")
}

rootProject.name = "imprint"

include(":imprint-model", ":imprint-archive", ":imprint-gradle-plugin")
project(":imprint-model").projectDir = file("model")
project(":imprint-archive").projectDir = file("archive")
project(":imprint-gradle-plugin").projectDir = file("gradle-plugin")

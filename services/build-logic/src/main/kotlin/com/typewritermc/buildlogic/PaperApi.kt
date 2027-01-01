package com.typewritermc.buildlogic

import org.gradle.api.Project
import org.gradle.api.attributes.java.TargetJvmVersion

/** Lets [classpaths] compile against Paper: adds its repository and asks them for libraries that run on Java 25. */
fun Project.paperApi(vararg classpaths: String) {
    repositories.maven { url = uri("https://repo.papermc.io/repository/maven-public/") }
    classpaths.forEach { name ->
        configurations.named(name) { attributes.attribute(TargetJvmVersion.TARGET_JVM_VERSION_ATTRIBUTE, 25) }
    }
}

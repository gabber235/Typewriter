import com.typewritermc.buildlogic.generateItemSources

plugins {
    id("com.typewritermc.basic-conventions")
    id("com.typewritermc.imprint")
    `java-library`
    `java-test-fixtures`
}

generateItemSources("records")

dependencies {
    api(project(":engine-api"))

    testImplementation(project(":typewriter-test-kit"))
}

typewriter {
    engineCapability {
        id = "typewritermc:minecraft"
        version = "1.0.0"
    }
}

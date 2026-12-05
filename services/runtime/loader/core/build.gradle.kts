plugins {
    id("com.typewritermc.basic-conventions")
    alias(libs.plugins.kotlin.serialize)
    alias(libs.plugins.gradle.buildconfig)
    `java-library`
    `java-test-fixtures`
}

buildConfig {
    packageName("com.typewritermc.loader")
    useKotlinOutput {
        topLevelConstants = true
        internalVisibility = false
    }
    buildConfigField<String>("LOADER_VERSION", provider { "${project.version}" })
}

dependencies {
    api(project(":loader-api"))
    implementation(project(":protocol-transport"))
    implementation("com.typewritermc:imprint-archive")
    api("com.typewritermc:imprint-model")
    api(libs.kotlin.coroutines.core)
    // The host serves kotlin.* to every runtime it loads (parent first), so it must also serve Kotlin's reflection
    // implementation: generated construction plans read primary constructors through it, and a runtime's own copy is
    // never consulted once the host's kotlin-stdlib answers.
    implementation(libs.kotlin.reflect)
    api(project(":service-sdk"))
    api(project(":telemetry"))
    implementation(platform(libs.koin.bom))
    implementation(libs.koin.core)
    implementation(project(":internal-utils"))
    implementation(project(":failures"))
    implementation(platform(libs.opentelemetry.bom))
    implementation(libs.opentelemetry.sdk)
    implementation(libs.opentelemetry.exporter.otlp)
    implementation(libs.opentelemetry.semconv)
    implementation(libs.kotlin.serialize.cbor)
    testFixturesApi(testFixtures(project(":loader-api")))
    testFixturesApi(testFixtures(project(":messaging")))
    testFixturesApi(testFixtures(project(":telemetry")))
    testFixturesApi(testFixtures(project(":file-transfer")))
    testFixturesApi(libs.kotlin.coroutines.test)
}

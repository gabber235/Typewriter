plugins {
    id("com.typewritermc.basic-conventions")
}

// Writes the item components of the Minecraft capability and Paper's adapters for them from the reviewed shapes in
// `schema`, once those agree with the pinned schema at every release. The modules that use the sources run it.
dependencies {
    implementation(libs.kotlin.serialize.json)
}

tasks.test {
    val schema = layout.projectDirectory.dir("schema")
    inputs.dir(schema).withPathSensitivity(PathSensitivity.RELATIVE).withPropertyName("schema")
    systemProperty("typewriter.minecraft.schema", schema.asFile.path)
}

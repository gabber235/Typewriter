package com.typewritermc.buildlogic

import org.gradle.api.DefaultTask
import org.gradle.api.Project
import org.gradle.api.attributes.Usage
import org.gradle.api.file.ConfigurableFileCollection
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.file.FileSystemOperations
import org.gradle.api.provider.Property
import org.gradle.api.tasks.CacheableTask
import org.gradle.api.tasks.Classpath
import org.gradle.api.tasks.Input
import org.gradle.api.tasks.InputDirectory
import org.gradle.api.tasks.Nested
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.PathSensitive
import org.gradle.api.tasks.PathSensitivity
import org.gradle.api.tasks.TaskAction
import org.gradle.jvm.toolchain.JavaLanguageVersion
import org.gradle.jvm.toolchain.JavaLauncher
import org.gradle.jvm.toolchain.JavaToolchainService
import org.gradle.kotlin.dsl.getByType
import org.gradle.kotlin.dsl.named
import org.gradle.kotlin.dsl.register
import org.gradle.process.ExecOperations
import org.jetbrains.kotlin.gradle.dsl.KotlinJvmProjectExtension
import javax.inject.Inject

/**
 * Writes Kotlin sources for the item components of the game, from the shapes reviewed in the `minecraft-schema` module.
 * It fails when the shapes do not agree with the pinned schema of the game.
 */
@CacheableTask
abstract class GenerateItemSources
    @Inject
    constructor(
        private val processes: ExecOperations,
        private val files: FileSystemOperations,
    ) : DefaultTask() {
        /** What to write: `records` for the types, `adapters` for how Paper saves them. */
        @get:Input
        abstract val kind: Property<String>

        @get:Classpath
        abstract val generator: ConfigurableFileCollection

        @get:InputDirectory
        @get:PathSensitive(PathSensitivity.RELATIVE)
        abstract val schema: DirectoryProperty

        @get:Nested
        abstract val launcher: Property<JavaLauncher>

        @get:OutputDirectory
        abstract val sources: DirectoryProperty

        @TaskAction
        fun write() {
            files.delete { delete(sources) }
            processes.javaexec {
                setExecutable(launcher.get().executablePath.asFile.path)
                classpath = generator
                mainClass.set("com.typewritermc.minecraft.schema.MainKt")
                args(kind.get(), schema.get().asFile.path, sources.get().asFile.path)
            }
        }
    }

/** Adds the generated item sources to the main sources of this project, before any other processing of them. [parts] is what to write. */
fun Project.generateItemSources(parts: String) {
    val program =
        configurations.create("itemSourceGenerator") {
            isCanBeConsumed = false
            attributes.attribute(Usage.USAGE_ATTRIBUTE, objects.named(Usage.JAVA_RUNTIME))
        }
    dependencies.add(program.name, project(":minecraft-schema"))
    val toolchains = extensions.getByType<JavaToolchainService>()
    val task =
        tasks.register<GenerateItemSources>("generateItemSources") {
            group = "build"
            description = "Writes the item components of the game as Kotlin $parts."
            kind.set(parts)
            generator.from(program)
            schema.set(project.rootProject.layout.projectDirectory.dir("runtime/engine/capabilities/minecraft-schema/schema"))
            launcher.set(toolchains.launcherFor { languageVersion.set(JavaLanguageVersion.of(GENERATOR_JAVA)) })
            sources.set(project.layout.buildDirectory.dir("generated/minecraft/kotlin"))
        }
    extensions.getByType<KotlinJvmProjectExtension>().sourceSets.named("main") { kotlin.srcDir(task) }
}

/** The Java release every module of the services targets. */
private const val GENERATOR_JAVA = 21

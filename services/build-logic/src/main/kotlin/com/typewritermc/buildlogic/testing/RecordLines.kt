package com.typewritermc.buildlogic.testing

import com.typewritermc.buildlogic.servicesDirectory
import org.gradle.api.tasks.testing.Test
import org.jacoco.core.analysis.Analyzer
import org.jacoco.core.analysis.CoverageBuilder
import org.jacoco.core.analysis.IClassCoverage
import org.jacoco.core.data.ExecutionData
import org.jacoco.core.data.ExecutionDataStore
import org.jacoco.core.internal.data.CRC64
import org.jacoco.core.tools.ExecFileLoader
import java.io.File
import java.util.zip.ZipFile

private const val JACOCO = "0.8.16"
private const val OWN_CLASSES = "com/typewritermc/"

/** Makes this task write `<into>/<suite>.lines` for each suite it runs: rows of a source path, a tab and line numbers. */
internal fun Test.recordLines(into: File) {
    // As plain files, since the configuration cache does not store a configuration.
    val agent =
        project.files(
            project.configurations.detachedConfiguration(project.dependencies.create("org.jacoco:org.jacoco.agent:$JACOCO:runtime")),
        )
    val recorder = temporaryDir.resolve("line-recorder.jar")
    val recordings = temporaryDir.resolve("recordings")
    val services = project.servicesDirectory
    val compiled = classpath
    classpath += project.files(recorder)
    systemProperty("typewriter.record.into", recordings.path)
    doFirst {
        recordings.deleteRecursively()
        recorder.parentFile.mkdirs()
        val bundled = checkNotNull(TestSelection::class.java.getResourceAsStream("/line-recorder.jar")) { "build-logic lacks its line recorder" }
        bundled.use { from -> recorder.outputStream().use(from::copyTo) }
        (this as Test).jvmArgs("-javaagent:${agent.singleFile}=output=none,includes=com.typewritermc.*")
    }
    doLast { writeLines(recordings, compiled.files, services, into) }
}

/** Turns every recording in [recordings] into the source lines it ran, of [services]' own code and the support of its tests. */
private fun writeLines(
    recordings: File,
    classpath: Set<File>,
    services: File,
    into: File,
) {
    val recorded = recordings.listFiles().orEmpty().filter { it.extension == "exec" }
    check(recorded.isNotEmpty()) { "The tests ran, but the recorder saw no suite, so nothing says which lines they need." }
    val classes = ownClasses(classpath)
    val sources = sourcePaths(services)
    into.mkdirs()
    recorded.parallelStream().forEach { recording ->
        val ran = ExecFileLoader().apply { load(recording) }.executionDataStore.contents.filter(ExecutionData::hasHits)
        val hits = ExecutionDataStore().apply { ran.forEach(::put) }
        val covered = CoverageBuilder()
        val analyzer = Analyzer(hits, covered)
        // Without its classes a recording would only look shorter, so a class nobody can read is left to the reader to see.
        ran.forEach { data -> classes[data.id]?.let { analyzer.analyzeClass(it, data.name) } }
        val prepared = covered.classes.groupBy({ "${it.packageName}/${it.sourceFileName}" }, ::preparation).mapValues { it.value.flatten() }
        val rows =
            covered.sourceFiles.flatMap { source ->
                val paths = sources["${source.packageName}/${source.name}"].orEmpty()
                val ran = (source.firstLine..source.lastLine).filter { it > 0 && source.getLine(it).instructionCounter.coveredCount > 0 }
                val lines = (ran + prepared["${source.packageName}/${source.name}"].orEmpty()).toSortedSet()
                if (lines.isEmpty()) emptyList() else paths.map { path -> "$path\t${lines.joinToString(",")}" }
            }
        into.resolve("${recording.nameWithoutExtension}.lines").writeText(rows.sorted().joinToString("") { "$it\n" })
    }
}

/**
 * The lines that prepare a [type] a suite ran: its static values, and the construction of an object. Java runs them once in a
 * process, so only the first suite of a group records them, while each suite that runs the class needs them. What these lines
 * call in another class still counts for the first suite only.
 */
internal fun preparation(type: IClassCoverage): List<Int> {
    if (type.methods.none { it.name == "<clinit>" }) return emptyList()
    return type.methods
        .filter { it.name == "<clinit>" || (it.name == "<init>" && it.desc == "()V") }
        .flatMap { method -> (method.firstLine..method.lastLine).filter { it > 0 && method.getLine(it).instructionCounter.totalCount > 0 } }
}

/** Our own classes on [classpath] by the id JaCoCo gives their bytes. */
private fun ownClasses(classpath: Set<File>): Map<Long, ByteArray> {
    val classes = mutableMapOf<Long, ByteArray>()

    fun add(bytes: ByteArray) {
        classes[CRC64.classId(bytes)] = bytes
    }
    for (entry in classpath) {
        if (entry.isDirectory) {
            entry.resolve(OWN_CLASSES).walk().filter { it.extension == "class" }.forEach { add(it.readBytes()) }
        } else if (entry.extension == "jar") {
            ZipFile(entry).use { archive ->
                archive.entries().asSequence().filter { it.name.startsWith(OWN_CLASSES) && it.name.endsWith(".class") }
                    .forEach { add(archive.getInputStream(it).use { bytes -> bytes.readBytes() }) }
            }
        }
    }
    return classes
}

private val SOURCE_SET = Regex("/src/([^/]+)/")
private val PACKAGE = Regex("""^package ([\w.]+)""", RegexOption.MULTILINE)

/** The source set of what tests share. A change of it can break each test that runs it. */
private const val TEST_SUPPORT = "testFixtures"

/**
 * The repository paths of the source files of [services] that are no tests, by their package and name as class files hold them.
 * Two modules can each have a file of one name, and a class file does not say which, so its lines count for both.
 */
internal fun sourcePaths(services: File): Map<String, List<String>> =
    services
        .walkTopDown()
        .onEnter { it.name != "build" && it.name != ".gradle" && it.name != "build-logic" }
        .filter { it.extension == "kt" || it.extension == "java" }
        .mapNotNull { file ->
            val path = file.relativeTo(services.parentFile).invariantSeparatorsPath
            val sourceSet = SOURCE_SET.find(path)?.groupValues?.get(1)
            if (sourceSet == null || (sourceSet != TEST_SUPPORT && sourceSet.contains("test", ignoreCase = true))) return@mapNotNull null
            val inPackage = PACKAGE.find(file.readText())?.groupValues?.get(1).orEmpty().replace('.', '/')
            "$inPackage/${file.name}" to path
        }.groupBy({ it.first }, { it.second })

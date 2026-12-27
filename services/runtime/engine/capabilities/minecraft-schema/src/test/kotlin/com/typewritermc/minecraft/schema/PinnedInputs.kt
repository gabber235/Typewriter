package com.typewritermc.minecraft.schema

import java.nio.file.Path
import kotlin.io.path.readText

/** The files the build itself reads, so a test proves what the build does. */
internal object PinnedInputs {
    private val directory = Path.of(requireNotNull(System.getProperty("typewriter.minecraft.schema")))

    val shapes: String = directory.resolve(SHAPES_FILE).readText()
    val schema: String = directory.resolve(SCHEMA_FILE).readText()
    val releases: String = directory.resolve(RELEASES_FILE).readText()

    /** What the check finds once [change] is made to the shapes. */
    fun problemsAfter(change: (String) -> String): List<String> = problems(change(shapes), schema, releases)

    private fun problems(
        shapes: String,
        schema: String,
        releases: String,
    ): List<String> = ShapeCheck(parseShapes(shapes), Schema.parse(schema), parseReleases(releases)).problems()
}

/** This text with [old], which it has exactly once, replaced, so a test cannot pass by changing nothing. */
internal fun String.replacingOnce(
    old: String,
    new: String,
): String {
    require(split(old).size == 2) { "`$old` is in the file ${split(old).size - 1} times." }
    return replace(old, new)
}

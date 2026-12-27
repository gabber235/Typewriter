package com.typewritermc.minecraft.schema

import java.nio.file.Path
import kotlin.io.path.createDirectories
import kotlin.io.path.readText
import kotlin.io.path.writeText

const val SHAPES_FILE = "items.shapes"
const val SCHEMA_FILE = "vanilla-mcdoc.json"
const val RELEASES_FILE = "releases.json"

/**
 * Writes the sources `records` for the Minecraft capability or `adapters` for Paper into a folder, from the files in the
 * schema folder. It writes nothing when the shapes do not agree with the pinned schema.
 */
fun main(arguments: Array<String>) {
    val (kind, schema, output) = arguments
    val directory = Path.of(schema)
    val shapes = parseShapes(directory.resolve(SHAPES_FILE).readText())
    val pinned = Schema.parse(directory.resolve(SCHEMA_FILE).readText())
    val problems = ShapeCheck(shapes, pinned, parseReleases(directory.resolve(RELEASES_FILE).readText())).problems()
    check(problems.isEmpty()) { "$SHAPES_FILE needs a review:\n" + problems.joinToString("\n") }
    sources(kind, shapes).forEach { (path, source) ->
        val file = Path.of(output).resolve(path)
        file.parent.createDirectories()
        file.writeText(source)
    }
}

internal fun sources(
    kind: String,
    shapes: Shapes,
): Map<String, String> =
    when (kind) {
        "records" -> RecordWriter(shapes).files()
        "adapters" -> AdapterWriter(shapes).files()
        else -> error("There are no `$kind` to write.")
    }

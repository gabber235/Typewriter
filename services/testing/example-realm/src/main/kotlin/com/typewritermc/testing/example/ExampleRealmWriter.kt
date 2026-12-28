package com.typewritermc.testing.example

import build.skir.Serializers
import kotlinx.coroutines.runBlocking
import skirout.editor.v1.authoring.AuthoringState
import skirout.editor.v1.catalog.EditorCatalog
import skirout.editor.v1.catalog.PreparationDraft
import java.nio.file.Path
import kotlin.io.path.createDirectories
import kotlin.io.path.writeBytes

/**
 * Writes the example realm into the directory of the first argument, from the packed artifacts the others name:
 * `catalog.bin` and `state.bin` as the panel receives them, and `starts.bin`, how each type starts.
 */
fun main(args: Array<String>) {
    val directory = Path.of(args.first()).createDirectories()
    val realm = runBlocking { exampleRealm(args.drop(1).map(Path::of)) }
    directory.resolve("catalog.bin").writeBytes(EditorCatalog.serializer.toBytes(realm.catalog).toByteArray())
    directory.resolve("state.bin").writeBytes(AuthoringState.serializer.toBytes(realm.state).toByteArray())
    directory.resolve("starts.bin").writeBytes(Serializers.list(PreparationDraft.serializer).toBytes(realm.starts).toByteArray())
}

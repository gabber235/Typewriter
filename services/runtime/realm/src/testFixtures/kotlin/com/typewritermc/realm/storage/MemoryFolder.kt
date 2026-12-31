package com.typewritermc.realm.storage

import java.nio.file.Files
import java.nio.file.Path
import kotlin.io.path.isDirectory
import kotlin.io.path.isWritable

/**
 * Runs [body] on a new folder that is gone afterwards, in the file system Linux keeps in memory when there is one. A
 * database on disk waits for the disk at every write, so on a busy machine a test of one would mostly time the disk.
 */
internal fun <T> inMemoryFolder(
    name: String,
    body: (Path) -> T,
): T {
    val memory = Path.of("/dev/shm").takeIf { it.isDirectory() && it.isWritable() }
    val folder = if (memory == null) Files.createTempDirectory(name) else Files.createTempDirectory(memory, name)
    return try {
        body(folder)
    } finally {
        folder.toFile().deleteRecursively()
    }
}

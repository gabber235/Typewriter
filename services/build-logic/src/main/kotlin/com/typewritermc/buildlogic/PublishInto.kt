package com.typewritermc.buildlogic

import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption

/** Copies each of [sources] into [target], each replacing its earlier copy at once, so a reader never sees half a JAR. */
fun publishInto(
    target: File,
    sources: Iterable<File>,
) {
    target.mkdirs()
    sources.forEach { source ->
        val temporary = target.resolve(".${source.name}.partial")
        source.copyTo(temporary, overwrite = true)
        Files.move(
            temporary.toPath(),
            target.resolve(source.name).toPath(),
            StandardCopyOption.ATOMIC_MOVE,
            StandardCopyOption.REPLACE_EXISTING,
        )
    }
}

package com.typewritermc.services.libs.utils

import java.nio.file.AtomicMoveNotSupportedException
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardCopyOption
import kotlin.io.path.createDirectories
import kotlin.io.path.writeBytes

/** Moves this file over [target] at once, or with an ordinary replacing move where the file system has no atomic one. */
fun Path.moveReplacing(target: Path) {
    try {
        Files.move(this, target, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
    } catch (_: AtomicMoveNotSupportedException) {
        Files.move(this, target, StandardCopyOption.REPLACE_EXISTING)
    }
}

/** Writes [bytes] beside this file and moves them into place with [moveReplacing]. It does not flush them to the disk. */
fun Path.replaceBytes(bytes: ByteArray) {
    parent.createDirectories()
    val temporary = resolveSibling("$fileName.partial")
    temporary.writeBytes(bytes)
    temporary.moveReplacing(this)
}

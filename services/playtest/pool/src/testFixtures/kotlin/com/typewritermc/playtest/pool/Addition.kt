package com.typewritermc.playtest.pool

import java.nio.file.Files
import java.nio.file.Path
import java.util.Properties
import kotlin.io.path.createDirectories
import kotlin.io.path.outputStream
import kotlin.io.path.writeText

/**
 * One game module's additions to Paper in a fresh folder, as its build writes them: [files] by their path in Paper's
 * folder, Paper's environment [env], the files Paper [awaits] before players join it, by what each means, and the
 * folders outside Paper's that [links] put in it.
 */
fun addition(
    files: Map<String, String> = mapOf(),
    env: Map<String, String> = mapOf(),
    awaits: Map<String, String> = mapOf(),
    links: Map<String, String> = mapOf(),
): Path {
    val dir = Files.createTempDirectory("addition")
    files.forEach { (path, text) ->
        val file = dir.resolve(PaperAdditions.FILES).resolve(path)
        file.parent.createDirectories()
        file.writeText(text)
    }
    if (env.isNotEmpty()) dir.resolve(PaperAdditions.ENV).writeProperties(env)
    if (awaits.isNotEmpty()) dir.resolve(PaperAdditions.AWAITS).writeProperties(awaits)
    if (links.isNotEmpty()) dir.resolve(PaperAdditions.LINKS).writeProperties(links)
    return dir
}

private fun Path.writeProperties(values: Map<String, String>) = outputStream().use { Properties().apply { putAll(values) }.store(it, null) }

package com.typewritermc.playtest.pool

/**
 * The Paper the pool runs, in its [folder]. Its [rules] say what the pool does at each thing it hears
 * about it. It keeps its connection, its process and when it booted.
 */
internal class Server(
    val folder: PaperFolder,
    val rules: PaperRules,
) {
    val name: String get() = folder.name
    val port: Int get() = folder.port
    var peer: Peer? = null
    var part: Part? = null
    var bootedAt = 0L
}

package com.typewritermc.playtest

import com.typewritermc.playtest.launch.PartFile
import kotlin.jvm.optionals.getOrNull

/**
 * The process of the game part whose folder in the pool folder is [folder] (`paper`,
 * `client-<player>`), from the part file the pool writes there as it starts the part; null while no
 * process of it runs.
 */
internal fun partProcess(folder: String): ProcessHandle? =
    PartFile
        .read(
            PlaytestSettings
                .fromSystemProperties()
                .poolDir
                .resolve(folder)
                .resolve(PartFile.NAME),
        ).flatMap(PartFile::running)
        .getOrNull()

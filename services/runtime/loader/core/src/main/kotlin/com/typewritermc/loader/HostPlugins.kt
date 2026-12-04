package com.typewritermc.loader

import com.typewritermc.imprint.ArtifactVersion
import kotlinx.serialization.Serializable

/**
 * The Paper plugins of the process that hosts the loader. The host reports [enabled] in each presence answer, so the
 * Realm decides which source parts its engines can run, and a runtime that loads a part using a plugin reaches that
 * plugin's classes through its [classLoader]. A host outside Paper has none.
 */
interface HostPlugins {
    /** The plugins enabled now, by the name and version Paper reports for each. */
    fun enabled(): List<EnabledPlugin>

    /** The class loader of the enabled plugin Paper reports as [name], or null when no such plugin is enabled. */
    fun classLoader(name: String): ClassLoader?

    /** The plugins of a host outside Paper: none. */
    data object None : HostPlugins {
        override fun enabled(): List<EnabledPlugin> = emptyList()

        override fun classLoader(name: String): ClassLoader? = null
    }
}

/**
 * A Paper plugin an engine host reports enabled, by the name and version Paper reports for it. Plugin versions follow no
 * standard, so [version] keeps the reported text and [leadingVersion] reads the version a range is checked against.
 */
@Serializable
data class EnabledPlugin(
    val name: String,
    val version: String,
) {
    /**
     * The leading numeric version of [version], with missing minor and patch numbers as zero: `1.7.3` for `1.7.3-b131`,
     * `2.11.6` for `2.11.6-SNAPSHOT`, `1.7.0` for `v1.7`. Null when [version] starts with no number.
     */
    val leadingVersion: ArtifactVersion?
        get() =
            LEADING_VERSION.find(version)?.let { match ->
                val (major, minor, patch) = match.destructured
                ArtifactVersion(
                    "${major.toBigInteger()}.${minor.ifEmpty { "0" }.toBigInteger()}.${patch.ifEmpty { "0" }.toBigInteger()}",
                )
            }
}

private val LEADING_VERSION = Regex("^[vV]?(\\d+)(?:\\.(\\d+))?(?:\\.(\\d+))?")

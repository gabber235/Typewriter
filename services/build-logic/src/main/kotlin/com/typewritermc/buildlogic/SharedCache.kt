package com.typewritermc.buildlogic

import org.gradle.api.Task

/**
 * Keeps what this task writes out of the build cache that the worktrees of one machine share, for [reason]. A CI runner
 * has one checkout, so there the task may use the cache.
 *
 * This is a function and no line of a build script, because the configuration cache restores a task without the script
 * that made it: a condition that reads a value of its script fails on every run after the first.
 */
fun Task.keepOutOfSharedCache(reason: String) {
    val inCi = project.providers.environmentVariable("CI").isPresent
    outputs.doNotCacheIf(reason) { !inCi }
}

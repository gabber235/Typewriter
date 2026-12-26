package com.typewritermc.stored

import com.typewritermc.types.TypewriterType
import kotlin.reflect.KClass

/**
 * The values of type [key] a server can have or lack, such as worlds. Each server lists its own in its [report], and
 * [facts] gives what holds for each one there, or null when that server cannot tell which it has. Content holds only the
 * key, never what a server says about it. When there is nothing to say but that a value exists, use [Known].
 *
 * [label] is what a creator calls one of these values, and [named] writes one out. With [open], a value no server lists
 * can still be right, such as a sound that only a resource pack has.
 *
 * [written] reads what a creator typed, and throws when that is no such value. With it a creator can choose a value no
 * server listed, as long as none of them would refuse it. [describe] writes out what a server says about a value.
 *
 * ```kotlin
 * object Skills : Reported<Skill, SkillReport, SkillFacts>(
 *     Skill::class, SkillReport::class, SkillFacts::class, "skill", Skill::name, SkillReport::skills,
 * )
 * ```
 */
@Suppress("LongParameterList")
open class Reported<K : Any, R : ServerReport, F : Any>(
    val key: KClass<K>,
    val report: KClass<R>,
    val fact: KClass<F>,
    val label: String,
    val named: (K) -> String,
    val facts: (R) -> Map<K, F>?,
    val open: Boolean = false,
    val written: ((String) -> K)? = null,
    val describe: ((F) -> String)? = null,
)

/** All a server says about a value when it only has it. */
@TypewriterType(id = "55fdfa8ba2b9438988b588ae89f6f3c7")
data object Known

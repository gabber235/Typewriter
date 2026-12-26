package com.typewritermc.stored

import kotlin.reflect.KClass

/**
 * How a creator picks a [type] by what servers say of the value of [reported] it holds as its [key], such as a block
 * together with the properties it has on each server. The picker lists the [plain] value of everything the servers have.
 *
 * [named] writes a value out, and [written] reads that back, and throws when a text is no such value. [continued] gives
 * the values a creator can go on to from the text they typed so far, and nothing when that names no key yet. It can ask
 * what each server that has a key says of it. A picker marks the values that what
 * [fits][com.typewritermc.formula.Dynamics.fits] refuses, so [continued] need not check them. [describe] writes out what
 * a server says of a value, or is null when there is nothing to add.
 */
@Suppress("LongParameterList") // Each says another thing about the type, by name where it is registered.
open class ReportedChoices<V : Any, K : Any, F : Any>(
    val type: KClass<V>,
    val reported: Reported<K, *, F>,
    val key: (V) -> K,
    val plain: (K) -> V,
    val named: (V) -> String,
    val written: (String) -> V,
    val continued: (text: String, facts: (K) -> List<F>) -> List<V>,
    val describe: ((V, F) -> String?)? = null,
)

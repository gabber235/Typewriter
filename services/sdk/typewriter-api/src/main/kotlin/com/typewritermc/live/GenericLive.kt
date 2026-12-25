package com.typewritermc.live

import com.typewritermc.authoring.BoundPath
import com.typewritermc.elements.Entry
import com.typewritermc.formula.Var
import com.typewritermc.identity.Identity
import com.typewritermc.stored.Key

/**
 * A live value whose type alone says what it is, so it needs no record of its own. Formulas read it by the name of [V]:
 * `protagonist.position` for a `Mirror<Protagonist, Position>`. A bare number or text says nothing about itself, so
 * such a value gets its own [Live] record.
 *
 * Its alias declares it to formulas. It belongs in the common source part, also when only one engine's part writes the
 * mirror, and the rule that writes it returns the alias.
 *
 * ```kotlin
 * typealias PlayerPosition = Mirror<Protagonist, Position>
 * ```
 */
data class Mirror<K : Identity, V : Any>(
    @Key val key: K,
    val value: V,
) : Live

/**
 * What the formula stored [at] an entry's field gives for [subject] now. The engine works it out while a handler on
 * its `Added`, `Changed` or `Removed` takes a `Candidate` of an entry with such a field. It has no value until everything
 * the formula reads has one, so a player who quits removes it and never changes it.
 *
 * ```kotlin
 * @Rule
 * suspend fun Changed<Watched<Boolean>>.start(entry: Candidate<FormulaEventEntry>) {
 *     if (new.value) entry.fire()
 * }
 * ```
 */
data class Watched<T>(
    @Key val at: BoundPath<out Var<T, *>>,
    @Key val subject: Identity,
    val value: T,
) : Live

/**
 * An entry with a formula that a handler watches through [Watched]. What that formula gives is kept for each player
 * instead of asked again for each event, so a roll in it stays, and the creator is warned.
 */
interface WatchedEntry : Entry

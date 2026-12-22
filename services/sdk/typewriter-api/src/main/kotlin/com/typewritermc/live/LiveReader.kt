package com.typewritermc.live

import com.typewritermc.formula.FormulaCall
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.FormulaFailureException
import com.typewritermc.formula.FormulaFunction
import skirout.editor.v1.type_catalog.FunctionTypeTemplate

/** The function formulas read a live type through, as KSP generates it from the type's keys and fields. */
fun liveReader(
    name: String,
    signature: FunctionTypeTemplate,
    invoke: FormulaCall.(arguments: List<Any?>) -> Any?,
): FormulaFunction = FormulaFunction(name, emptyList(), signature, emptySet(), live = true, invoke)

/** The value of [key]. No value fails the formula, which `.orNull` turns into null. */
fun <T : Live> FormulaCall.present(key: LiveKey<T>): T =
    when (val answer = live(key)) {
        is LiveAnswer.Present -> answer.value
        is LiveAnswer.Absent -> throw FormulaFailureException(FormulaFailure.NoValue(answer.because))
    }

/** Whether [key] has a value, which is all a type without fields beyond its keys says. */
fun <T : Live> FormulaCall.exists(key: LiveKey<T>): Boolean = live(key) is LiveAnswer.Present

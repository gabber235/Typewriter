package com.typewritermc.presentation

import com.typewritermc.dsl.TypewriterDsl
import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import skirout.editor.v1.presentation.ButtonVariant
import skirout.editor.v1.presentation.BytesEditingEncoding
import skirout.editor.v1.presentation.ColorEditingRepresentation
import skirout.editor.v1.presentation.ColorPickerFormat
import skirout.editor.v1.presentation.ControlDensity
import skirout.editor.v1.presentation.DateTimePickerPresentation
import skirout.editor.v1.presentation.InputTextAlignment
import skirout.editor.v1.presentation.MarkupLook
import skirout.editor.v1.presentation.NumericSteppers
import skirout.editor.v1.presentation.SliderInteraction
import skirout.editor.v1.presentation.SliderOrientation
import skirout.editor.v1.presentation.SliderValueDisplay
import skirout.editor.v1.presentation.TextCapitalization
import skirout.editor.v1.presentation.TextPurpose
import skirout.editor.v1.presentation.TogglePosition
import skirout.editor.v1.presentation.TogglePresentation

interface GlyphContentScope {
    fun icon(
        id: String,
        color: PresentationColor? = null,
        size: Double? = null,
    )

    fun noIcon()
}

@TypewriterDsl
interface InputContentScope : GlyphContentScope {
    fun placeholder(value: String)

    fun placeholder(value: Expr<String, Handled>)

    fun prefix(body: Layout.() -> Unit)

    fun suffix(body: Layout.() -> Unit)
}

@TypewriterDsl
interface InputAppearanceScope {
    fun iconColor(value: PresentationColor)

    fun iconSize(value: Double)

    fun iconSize(value: Expr<Double, Handled>)

    fun textStyle(value: TextStyle)

    fun density(value: ControlDensity)

    fun padding(value: PresentationInsets)

    fun fill(value: PresentationColor)

    fun border(value: PresentationBorder)

    fun noBorder()

    fun radius(value: PresentationRadius)
}

interface TextEntryAppearanceScope : InputAppearanceScope {
    fun placeholderStyle(value: TextStyle)

    fun labelStyle(value: TextStyle)

    fun descriptionStyle(value: TextStyle)

    fun alignment(value: InputTextAlignment)
}

interface TextEntryInteractionScope {
    fun selectAllOnFocus(value: Boolean = true)
}

interface NumericInteractionScope<N> {
    fun minimum(value: N)

    fun minimum(value: Expr<N, Handled>)

    fun maximum(value: N)

    fun maximum(value: Expr<N, Handled>)

    fun step(value: N)

    fun step(value: Expr<N, Handled>)

    fun steppers(value: NumericSteppers)

    fun editingLocale(value: String)

    fun editingLocale(value: Expr<String, Handled>)
}

interface NumericInputScope<N> :
    TextEntryAppearanceScope,
    InputContentScope,
    TextEntryInteractionScope,
    ValueMappingScope<N>,
    NumericInteractionScope<N>

sealed interface TextLines {
    data object Single : TextLines

    data class Multiple(
        val minimum: Int = 1,
        val maximum: Int? = null,
    ) : TextLines {
        init {
            require(minimum > 0)
            require(maximum == null || maximum >= minimum)
        }
    }
}

sealed interface TextLengthPolicy {
    val maximum: Int

    data class CounterOnly(
        override val maximum: Int,
    ) : TextLengthPolicy {
        init {
            require(maximum > 0)
        }
    }

    data class Enforced(
        override val maximum: Int,
    ) : TextLengthPolicy {
        init {
            require(maximum > 0)
        }
    }
}

sealed interface CharacterFilter {
    data class Allow(
        val pattern: String,
    ) : CharacterFilter

    data class Deny(
        val pattern: String,
    ) : CharacterFilter
}

interface TextEditingScope {
    fun lines(value: TextLines)

    fun purpose(value: TextPurpose)

    fun capitalization(value: TextCapitalization)

    fun suggestions(value: Boolean)

    fun length(value: TextLengthPolicy)

    fun characterFilter(value: CharacterFilter)

    /** Shows what each of the [tags] makes of the text up to its end while it is written, such as `<bold>` up to `</bold>`. */
    fun markup(tags: Map<String, MarkupLook>)
}

interface TextInputScope :
    TextEntryAppearanceScope,
    InputContentScope,
    TextEntryInteractionScope,
    ValueMappingScope<String>,
    TextEditingScope

interface ValueExpressionScope<V> {
    val value: Expr<V, Handled>
}

interface ValueMappingScope<V> {
    fun onComplete(body: ValueExpressionScope<V>.() -> Expr<V, Handled>)

    fun display(body: ValueExpressionScope<V>.() -> Expr<String, Handled>)
}

interface PopupAppearanceScope {
    fun minimumPopupWidth(value: Double)

    fun minimumPopupWidth(value: Expr<Double, Handled>)

    fun maximumPopupWidth(value: Double)

    fun maximumPopupWidth(value: Expr<Double, Handled>)

    fun maximumExtent(value: Double)

    fun maximumExtent(value: Expr<Double, Handled>)

    fun popupPadding(value: PresentationInsets)

    fun popupFill(value: PresentationColor)

    fun popupBorder(value: PresentationBorder)

    fun popupRadius(value: PresentationRadius)
}

interface DateTimeInputScope :
    TextEntryAppearanceScope,
    InputContentScope,
    TextEntryInteractionScope,
    ValueMappingScope<kotlin.time.Instant>,
    PopupAppearanceScope {
    fun includeDate(value: Boolean)

    fun includeTime(value: Boolean)

    fun minimum(value: kotlin.time.Instant)

    fun minimum(value: Expr<kotlin.time.Instant, Handled>)

    fun maximum(value: kotlin.time.Instant)

    fun maximum(value: Expr<kotlin.time.Instant, Handled>)

    fun timeIncrement(value: kotlin.time.Duration)

    fun presentation(value: DateTimePickerPresentation)
}

interface DurationInputScope :
    TextEntryAppearanceScope,
    InputContentScope,
    TextEntryInteractionScope,
    ValueMappingScope<kotlin.time.Duration> {
    fun minimum(value: kotlin.time.Duration)

    fun minimum(value: Expr<kotlin.time.Duration, Handled>)

    fun maximum(value: kotlin.time.Duration)

    fun maximum(value: Expr<kotlin.time.Duration, Handled>)

    fun step(value: kotlin.time.Duration)

    fun step(value: Expr<kotlin.time.Duration, Handled>)
}

interface ColorInputScope :
    TextEntryAppearanceScope,
    InputContentScope,
    TextEntryInteractionScope,
    ValueMappingScope<com.typewritermc.types.Color>,
    PopupAppearanceScope {
    fun includeAlpha(value: Boolean)

    fun editingRepresentation(value: ColorEditingRepresentation)

    fun pickerFormat(value: ColorPickerFormat)

    fun showSwatch(value: Boolean = true)

    fun showFormatSelector(value: Boolean = true)

    fun showCopyAction(value: Boolean = true)

    fun offeredSwatches(value: List<com.typewritermc.types.Color>)

    fun offeredSwatches(value: Expr<List<com.typewritermc.types.Color>, Handled>)
}

interface BytesInputScope :
    TextEntryAppearanceScope,
    InputContentScope,
    TextEntryInteractionScope,
    ValueMappingScope<List<Byte>> {
    fun editingEncoding(value: BytesEditingEncoding)

    fun groupSize(value: Int)

    fun showCount(value: Boolean = true)
}

interface ToggleInputScope : InputAppearanceScope {
    fun presentation(value: TogglePresentation)

    fun position(value: TogglePosition)

    fun trueLabel(value: String)

    fun trueLabel(value: Expr<String, Handled>)

    fun falseLabel(value: String)

    fun falseLabel(value: Expr<String, Handled>)

    fun thumbColor(value: PresentationColor)

    fun trackColor(value: PresentationColor)

    fun checkColor(value: PresentationColor)
}

interface SliderInputScope<N> : InputAppearanceScope {
    fun divisions(value: Int)

    fun divisions(value: Expr<Int, Handled>)

    fun showValue(value: SliderValueDisplay)

    fun display(body: ValueExpressionScope<N>.() -> Expr<String, Handled>)

    fun showTicks(value: Boolean = true)

    fun orientation(value: SliderOrientation)

    fun interaction(value: SliderInteraction)

    fun activeColor(value: PresentationColor)

    fun inactiveColor(value: PresentationColor)

    fun thumbColor(value: PresentationColor)

    fun trackHeight(value: Double)
}

interface SelectInputScope<V> :
    TextEntryAppearanceScope,
    InputContentScope,
    PopupAppearanceScope {
    /** Shows the choices as a dropdown; only a dropdown can also accept a custom value. */
    fun dropdown(configure: DropdownChoiceScope<V>.() -> Unit = {})

    /** Shows the choices as a row of segments. */
    fun segmented()

    /** Shows the choices as radio buttons. */
    fun radio()

    fun filtering(value: Boolean = true)

    fun maximumMenuHeight(value: Double)

    fun maximumMenuHeight(value: Expr<Double, Handled>)

    fun selectedTextStyle(value: TextStyle)

    fun optionContent(
        id: String,
        body: Layout.() -> Unit,
    )

    fun optionEnabled(
        id: String,
        value: Expr<Boolean, Handled>,
    )

    fun optionDisabledReason(
        id: String,
        value: String,
    )

    fun optionDisabledReason(
        id: String,
        value: Expr<String, Handled>,
    )
}

/** A dropdown of choices, which may accept a value typed into it besides its options. */
interface DropdownChoiceScope<V> {
    /**
     * Accepts a custom value: [parse] maps the typed query, its receiver, to the value it names, or to a missing
     * value when the query names none.
     */
    fun customValue(parse: Expr<String, Handled>.() -> Expr<V, com.typewritermc.expression.MissingPolicy>)
}

interface ActionAppearanceScope : InputAppearanceScope {
    fun variant(value: ButtonVariant)

    fun tooltip(value: String)

    fun tooltip(value: Expr<String, Handled>)
}

interface ButtonScope :
    ActionAppearanceScope,
    GlyphContentScope {
    /**
     * Adds a smaller action beside this button, such as emptying the field the button fills. The panel shows it while the
     * button or one of its actions is hovered or focused, and always where touch is the input, so [label] must say what it
     * does. Actions keep the order they are added in.
     */
    fun secondary(
        id: String,
        icon: Expr<String, Handled>,
        label: Expr<String, Handled>,
        action: PresentationAction,
    )
}

/** What can be done with a value, in the order it is added. */
interface ActionsScope {
    fun action(
        id: String,
        icon: String,
        label: Expr<String, Handled>,
        action: PresentationAction,
    )
}

interface IconButtonScope : ActionAppearanceScope

interface MenuItemScope : GlyphContentScope {
    fun description(value: String)

    fun description(value: Expr<String, Handled>)

    fun enabledIf(value: Expr<Boolean, Handled>)

    fun disabledReason(value: String)

    fun disabledReason(value: Expr<String, Handled>)
}

interface MenuScope :
    ActionAppearanceScope,
    PopupAppearanceScope {
    fun item(
        id: String,
        label: Expr<String, Handled>,
        action: PresentationAction,
        configure: MenuItemScope.() -> Unit = {},
    )

    fun separator(id: String)
}

/** Reusable sparse paint. Its expressions are lowered and checked where [InputAppearanceLayout.withInputAppearance] applies it. */
class InputAppearance internal constructor(
    internal val configure: TextEntryAppearanceScope.() -> Unit,
)

fun inputAppearance(configure: TextEntryAppearanceScope.() -> Unit): InputAppearance = InputAppearance(configure)

interface InputAppearanceLayout {
    fun withInputAppearance(
        appearance: InputAppearance,
        body: Layout.() -> Unit,
    )
}

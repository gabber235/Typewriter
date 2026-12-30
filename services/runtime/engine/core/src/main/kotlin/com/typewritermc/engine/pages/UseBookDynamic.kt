package com.typewritermc.engine.pages

import com.typewritermc.authoring.bind
import com.typewritermc.authoring.orNull
import com.typewritermc.formula.BindBuilder
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.definitionVar
import com.typewritermc.library.BookFields
import com.typewritermc.library.FilledPerUseDraft
import com.typewritermc.library.OutletDefinition
import com.typewritermc.library.OutletFields
import com.typewritermc.library.reusable
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.nullable
import com.typewritermc.types.setValue
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeUse

@TypewriterDynamicProvider
object UseBookDynamic : DynamicProvider {
    override fun Dynamics.register() {
        bind(UseBookBind.T) { bindValues(it) }
    }

    /** One field for each value a use of the book fills in, and one for each outlet that something in the book leads to. */
    private fun BindBuilder.bindValues(use: UseBookDraft<*>) {
        val book = use.book.orNull()?.target ?: return
        val reuse = binding(BookFields.reuse.bind(book)).orNull()?.reusable() ?: return
        val filled = reuse.filled.orNull() ?: return
        filled
            .items()
            .orNull()
            .orEmpty()
            .mapNotNull { filled.item(it).orNull() }
            .distinctBy { it.entry.orNull()?.target }
            .forEach { bindFilled(it) }
        read(BookFields.points.bind(book)).orNull().orEmpty().forEach { point ->
            val outlet = point.target
            val connects = read(OutletFields.connects.bind(outlet)).orNull()?.use ?: return@forEach
            bindOutlet(outlet.value, connects, read(OutletFields.required.bind(outlet)).orNull() == true)
        }
    }

    /** One a use can leave out is null then, which no value of it is: a null of its own is a [com.typewritermc.formula.Var.Value]. */
    private fun BindBuilder.bindFilled(filled: FilledPerUseDraft) {
        val entry = filled.entry.orNull() ?: return
        val value = definitionVar(entry.typeArgument(0))
        if (filled.required.orNull() == false) {
            field(entry.target.value, value.nullable(), DataValue.NULL)
        } else {
            field(entry.target.value, value)
        }
    }

    /** What a use can leave empty is an empty list where more than one thing can hang, and null where only one can. */
    private fun BindBuilder.bindOutlet(
        outlet: String,
        connects: TypeUse,
        required: Boolean,
    ) {
        val many = connects.named
        val none =
            when (many?.definition) {
                StandardTypes.list -> DataValue.named(many, DataValue.listValue(emptyList()))
                StandardTypes.set -> DataValue.named(many, DataValue.setValue(emptyList()))
                else -> null
            }
        when {
            required -> field(outlet, connects)
            none != null -> field(outlet, connects, none)
            else -> field(outlet, connects.nullable(), DataValue.NULL)
        }
    }
}

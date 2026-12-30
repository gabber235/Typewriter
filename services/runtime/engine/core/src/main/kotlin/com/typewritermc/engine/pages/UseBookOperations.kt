package com.typewritermc.engine.pages

import com.typewritermc.elements.ElementOperation
import com.typewritermc.elements.ElementOperationSpec
import com.typewritermc.operations.PreparedOperation
import com.typewritermc.operations.turnIntoBook
import com.typewritermc.types.TypewriterType
import skirout.editor.v1.operation.OperationGroup

/** The [title] of the new book, and the [name] of its first use, such as `Gate` and `north_gate`. */
@TypewriterType(id = "5be1c94fa07d4c2883d6f91e2a70b4c5")
data class NewReusableBook(
    val title: String,
    val name: String,
)

/** Moves the selected entries into a reusable book of their own, and puts the first use of it in their place. */
object TurnIntoReusableBook : ElementOperation<NewReusableBook> {
    override fun ElementOperationSpec<NewReusableBook>.declare(): PreparedOperation {
        appearance {
            label("Turn into a reusable book")
            icon("mdi:book-plus-multiple-outline")
            group(OperationGroup.ORGANIZE, order = 60)
        }
        return prepare {
            val use = subjects.turnIntoBook(title = input.title, use = UseBookDefinition.id, name = input.name)
            selectAfterStaging(listOf(use))
        }
    }
}

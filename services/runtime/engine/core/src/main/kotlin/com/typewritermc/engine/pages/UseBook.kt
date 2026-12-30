package com.typewritermc.engine.pages

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.library.Book
import com.typewritermc.library.BookUse
import com.typewritermc.library.BookUses
import com.typewritermc.library.ConnectablePage
import com.typewritermc.library.PageElements
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/**
 * One use of a reusable [book], such as one gate of twelve. [T] follows from the book: a field for each value the use fills
 * in and one for each outlet, both under the id of what they are for, so a rename in the book changes nothing here. It can
 * stand on any page of a kind that its book has an inlet or outlet on.
 */
@TypewriterType(id = "7ad1f38c0e5b4926b7c4e90d2f6a81b3")
@TypewriterDisplay(name = "Use Book", icon = "material-symbols:auto-stories", color = "#3F51B5")
data class UseBook<T>(
    override val page: Ref<PageElements.Element, ConnectablePage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    override val book: Ref<BookUses.Use, Book>,
    val values: T,
) : ChainEntry,
    BookUse

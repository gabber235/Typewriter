package com.typewritermc.discovery

import com.typewritermc.library.BOOK_IN_USE
import com.typewritermc.library.Book
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.BookUse
import com.typewritermc.library.BookUseDefinition
import com.typewritermc.library.Inlet
import com.typewritermc.library.InletDefinition
import com.typewritermc.library.Outlet
import com.typewritermc.library.OutletDefinition
import com.typewritermc.library.Point
import com.typewritermc.library.PointDefinition
import com.typewritermc.library.ReusableDefinition
import com.typewritermc.library.UsedBookDefinition
import com.typewritermc.stored.OF_USE
import skirout.editor.v1.catalog.ReuseTypes
import skirout.editor.v1.catalog.TypeField

/** What an editor needs to show the inlets and outlets of books, and to link through them. */
internal fun publishedReuse(): ReuseTypes =
    ReuseTypes(
        setting = TypeField(definition = BookDefinition.id, field = Book::reuse.name),
        reusable = ReusableDefinition.id,
        use = TypeField(definition = BookUseDefinition.id, field = BookUse::book.name),
        point = TypeField(definition = PointDefinition.id, field = Point::page.name),
        inlet = TypeField(definition = InletDefinition.id, field = Inlet::leadsTo.name),
        outlet = TypeField(definition = OutletDefinition.id, field = Outlet::connects.name),
        used = UsedBookDefinition.id,
        inUse = BOOK_IN_USE,
        ofUse = OF_USE,
    )

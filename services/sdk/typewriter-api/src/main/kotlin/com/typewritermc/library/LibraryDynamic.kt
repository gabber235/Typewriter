package com.typewritermc.library

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.bind
import com.typewritermc.authoring.orNull
import com.typewritermc.elements.ElementFields
import com.typewritermc.formula.BindParameter
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.types.catalog.BindKey
import com.typewritermc.types.toSkir

@OptIn(GeneratedSdkApi::class)
private val BookInUse = BindParameter(BindKey(BookDefinition.id, BOOK_IN_USE), BookDraftType)

/**
 * What library content can see: a page's elements see each other by name, and a book's pages see the elements of
 * every page of that book. A nearer level wins, so an element on the same page beats one on another page. Each element
 * and each page is its own item, so renaming or adding one element runs only that element's block again.
 */
@TypewriterDynamicProvider
object LibraryDynamic : DynamicProvider {
    override fun Dynamics.register() {
        takes(OutletFields.gives)
        bind(BookInUse.beside(BOOK_IN_USE)) {}
        each(PageDraftType) { page ->
            scopeContents {
                // A broken field on one element only drops that element.
                each(PageFields.elements.bind(page.id)) { element ->
                    read(ElementFields.name.bind(element.target)).orNull()?.takeIf { it.isNotBlank() }?.let { name ->
                        resource(name, element.target.toSkir())
                    }
                }
            }
        }
        each(BookDraftType) { book ->
            scopeContents { each(BookFields.pages.bind(book.id)) { page -> include(page.target.toSkir()) } }
        }
    }
}

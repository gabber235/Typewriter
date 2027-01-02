package com.typewritermc.library

import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.shortcuts.trim
import com.typewritermc.presentation.PresentationReference
import com.typewritermc.presentation.SelectionReach

/** One import list looks the same wherever it stands, on a book and on a configuration set. */
object ImportsSdkProvider : Authoring, PresentationReference {
    val bookImportRules = BookImportDefinition.rules { shortName { singleLine() } }

    val bookImportView =
        BookImportDefinition.presentation {
            book { linkInput() }
            shortName {
                label("Short name")
                textInput { onComplete { value.trim() } }
            }
        }

    val importsView =
        ImportsDefinition.presentation(shared = this) {
            val tagOptions = libraryTagCollectionSource()
            val tagged = SelectionReach(end = BookTags.contract.first, below = TagParents.contract.first)
            selection(emptyText = "Add a book to use its contents here. Add a tag to include a group of books.") {
                takesIn {
                    books {
                        listInput {
                            allowReorder(false)
                            additions { existing("Book", BOOK_ICON, about = "Use the entries this book shares.") }
                        }
                    }
                }
                takesIn(reach = tagged) {
                    tags {
                        collectionInput {
                            items { linkInput(source = tagOptions) }
                            additions { existing("Tag", TAG_ICON, about = "Include books with this tag or any tag below it.") }
                        }
                    }
                }
                leavesOut {
                    excludedBooks {
                        collectionInput {
                            items { linkInput() }
                            additions { existing("A book", BOOK_ICON, about = "Exclude this book even if a tag includes it.") }
                        }
                    }
                }
                leavesOut(reach = tagged) {
                    excludedTags {
                        collectionInput {
                            items { linkInput(source = tagOptions) }
                            additions { existing("Books with a tag", TAG_ICON, about = "Exclude books with this tag or any tag " +
                                "below it, even if you added them by name.") }
                        }
                    }
                }
            }
        }
}

private const val BOOK_ICON = "material-symbols:book"
private const val TAG_ICON = "material-symbols:label"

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
            selection(emptyText = "Nothing yet. Add a book to use what it holds, or a tag for every book that has it.") {
                takesIn {
                    books {
                        listInput {
                            allowReorder(false)
                            additions { existing("Book", BOOK_ICON, about = "What it holds can be used here") }
                        }
                    }
                }
                takesIn(reach = tagged) {
                    tags {
                        collectionInput {
                            items { linkInput(source = tagOptions) }
                            additions { existing("Tag", TAG_ICON, about = "Every book that has it, or a tag below it") }
                        }
                    }
                }
                leavesOut {
                    excludedBooks {
                        collectionInput {
                            items { linkInput() }
                            additions { existing("A book", BOOK_ICON, about = "Never used here, also when a tag brings it in") }
                        }
                    }
                }
                leavesOut(reach = tagged) {
                    excludedTags {
                        collectionInput {
                            items { linkInput(source = tagOptions) }
                            additions { existing("Books with a tag", TAG_ICON, about = "Never uses a book that has it, or a tag below it") }
                        }
                    }
                }
            }
        }
}

private const val BOOK_ICON = "material-symbols:book"
private const val TAG_ICON = "material-symbols:label"

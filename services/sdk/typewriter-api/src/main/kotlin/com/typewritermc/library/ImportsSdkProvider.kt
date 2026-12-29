package com.typewritermc.library

import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.shortcuts.trim
import com.typewritermc.presentation.PresentationReference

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
            books { label("Books") }
            tags {
                label("Tags")
                collectionInput { items { linkInput(source = tagOptions) } }
            }
            excludedBooks {
                label("Excluded books")
                collectionInput { items { linkInput() } }
            }
            excludedTags {
                label("Excluded tags")
                collectionInput { items { linkInput(source = tagOptions) } }
            }
        }
}

package com.typewritermc.library

import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.literal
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
            books {
                label("Books")
                description(literal("What these books hold can be used here"))
            }
            tags {
                label("Books with a tag")
                description(literal("Every book that has one of these tags, or a tag below it"))
                collectionInput { items { linkInput(source = tagOptions) } }
            }
            excludedBooks {
                label("Books left out")
                description(literal("Never used here, also when a tag brings them in"))
                collectionInput { items { linkInput() } }
            }
            excludedTags {
                label("Tags left out")
                description(literal("Never uses a book that has one of these tags"))
                collectionInput { items { linkInput(source = tagOptions) } }
            }
        }
}

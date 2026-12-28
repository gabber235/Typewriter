@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.authoring

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacementDefinition
import com.typewritermc.authoring.boundCollectionPath
import com.typewritermc.authoring.edit.itemsOrNull
import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.patch
import com.typewritermc.authoring.root
import com.typewritermc.authoring.x
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.library.Book
import com.typewritermc.library.BookFields
import com.typewritermc.library.BookImport
import com.typewritermc.library.BookTags
import com.typewritermc.library.Importer
import com.typewritermc.library.Imports
import com.typewritermc.library.ImportsDefinition
import com.typewritermc.library.Tag
import com.typewritermc.library.TagDefinition
import com.typewritermc.library.TagFields
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.parents
import com.typewritermc.library.tag
import com.typewritermc.library.tags
import com.typewritermc.library.taxonomy
import com.typewritermc.realm.edit.layer
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.itemIds
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.setup
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.namedUse
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath

val ImportsTest by testSuite {
    // The tag "money" stands below "utility". Economy has "money", Party has "utility", Dragon and Guild have none.
    val shelf =
        setup("imports-shelf") {
            val (utility, money) =
                taxonomy {
                    val above = tags.tag("utility")
                    above to tags.tag("money") { parents = setOf(above) }
                }
            library {
                Shelf(
                    dragon = books.book("dragon") { handle },
                    guild = books.book("guild") { handle },
                    economy =
                        books.book("economy") {
                            tags = setOf(money)
                            handle
                        },
                    party =
                        books.book("party") {
                            tags = setOf(utility)
                            handle
                        },
                    utility = utility,
                    money = money,
                )
            }
        }

    test("a book without imports can use no other book") {
        withSetup(shelf) { shelf ->
            importedBy(shelf.dragon).shouldBeEmpty()
            importersOf(shelf.economy).shouldBeEmpty()
        }
    }

    test("an imported book can be used, and does not use its importer back") {
        withSetup(shelf) { shelf ->
            imports(shelf.dragon, Imports(books = listOf(BookImport(Ref(shelf.party.id), "friends"))))

            importedBy(shelf.dragon) shouldBe setOf(shelf.party)
            importersOf(shelf.party) shouldBe setOf(shelf.dragon)
            importedBy(shelf.party).shouldBeEmpty()
        }
    }

    test("two books can import each other, and neither is its own import") {
        withSetup(shelf) { shelf ->
            imports(shelf.dragon, Imports(books = listOf(BookImport(Ref(shelf.guild.id)))))
            imports(shelf.guild, Imports(books = listOf(BookImport(Ref(shelf.dragon.id)))))

            importedBy(shelf.dragon) shouldBe setOf(shelf.guild)
            importedBy(shelf.guild) shouldBe setOf(shelf.dragon)
        }
    }

    test("what an imported book imports stays out") {
        withSetup(shelf) { shelf ->
            imports(shelf.party, Imports(books = listOf(BookImport(Ref(shelf.guild.id)))))
            imports(shelf.dragon, Imports(books = listOf(BookImport(Ref(shelf.party.id)))))

            importedBy(shelf.dragon) shouldBe setOf(shelf.party)
            importersOf(shelf.guild) shouldBe setOf(shelf.party)
        }
    }

    test("a tag brings in the books that have it or a tag below it, but never the importer") {
        withSetup(shelf) { shelf ->
            imports(shelf.dragon, Imports(tags = setOf(Ref(shelf.utility.id))))
            imports(shelf.guild, Imports(tags = setOf(Ref(shelf.money.id))))
            imports(shelf.party, Imports(tags = setOf(Ref(shelf.utility.id))))

            importedBy(shelf.dragon) shouldBe setOf(shelf.economy, shelf.party)
            importedBy(shelf.guild) shouldBe setOf(shelf.economy)
            importedBy(shelf.party) shouldBe setOf(shelf.economy)
            importersOf(shelf.economy) shouldBe setOf(shelf.dragon, shelf.guild, shelf.party)
        }
    }

    test("an exclude wins over the import of a tag and over the import of the book itself") {
        withSetup(shelf) { shelf ->
            imports(shelf.dragon, Imports(tags = setOf(Ref(shelf.utility.id)), excludedBooks = setOf(Ref(shelf.party.id))))
            imports(
                shelf.guild,
                Imports(
                    books = listOf(BookImport(Ref(shelf.economy.id)), BookImport(Ref(shelf.dragon.id))),
                    excludedTags = setOf(Ref(shelf.utility.id)),
                ),
            )

            importedBy(shelf.dragon) shouldBe setOf(shelf.economy)
            importedBy(shelf.guild) shouldBe setOf(shelf.dragon)
            importersOf(shelf.party).shouldBeEmpty()
            importersOf(shelf.economy) shouldBe setOf(shelf.dragon)
        }
    }

    test("a tag put on or taken off a book changes what an import of the tag brings in") {
        withSetup(shelf) { shelf ->
            imports(shelf.dragon, Imports(tags = setOf(Ref(shelf.utility.id))))
            importedBy(shelf.dragon) shouldBe setOf(shelf.economy, shelf.party)
            importersOf(shelf.guild).shouldBeEmpty()

            val onGuild = boundCollectionPath(ValueLocation.of(shelf.guild.id.toSkir(), BookFields.tags.path))
            val tagLink =
                BookTags.Book.Definition.id
                    .namedUse(listOf(TagDefinition.id.use()))
                    .use
            commit { insert(onGuild, null, encoder.encode(tagLink, Ref<Nothing, Nothing>(shelf.money.id))) }.shouldBeCommitted()
            importedBy(shelf.dragon) shouldBe setOf(shelf.economy, shelf.party, shelf.guild)
            importersOf(shelf.guild) shouldBe setOf(shelf.dragon)

            commit { remove(onGuild, resources.getValue(shelf.guild.id.toSkir()).itemIds("tags").single()) }.shouldBeCommitted()
            importedBy(shelf.dragon) shouldBe setOf(shelf.economy, shelf.party)
            importersOf(shelf.guild).shouldBeEmpty()
        }
    }

    test("a tag that leaves the tag above it takes its books out of the imports of that tag") {
        withSetup(shelf) { shelf ->
            imports(shelf.dragon, Imports(tags = setOf(Ref(shelf.utility.id))))
            val aboveMoney = boundCollectionPath(ValueLocation.of(shelf.money.id.toSkir(), TagFields.parents.path))

            commit { remove(aboveMoney, resources.getValue(shelf.money.id.toSkir()).itemIds("parents").single()) }.shouldBeCommitted()

            importedBy(shelf.dragon) shouldBe setOf(shelf.party)
            importersOf(shelf.economy).shouldBeEmpty()
        }
    }

    test("deleting an imported book takes its line out of the imports and leaves the other lines") {
        withSetup(shelf) { shelf ->
            imports(shelf.dragon, Imports(books = listOf(BookImport(Ref(shelf.party.id), "friends"), BookImport(Ref(shelf.guild.id)))))

            commit(EditIntent.createDeleteResource(id = shelf.party.id.toSkir())).shouldBeCommitted()

            val lines = ValuePath.root.field("imports").field("books")
            resources
                .getValue(shelf.dragon.id.toSkir())
                .valueAt(lines)
                ?.itemsOrNull()
                ?.size shouldBe 1
            importedBy(shelf.dragon) shouldBe setOf(shelf.guild)
        }
    }

    test("a configuration set has imports of its own") {
        withSetup(shelf) { shelf ->
            val set = SetupHandle<Importer>(ResourceId("prices"))
            val edits = layer("prices", ConfigurationScope.Realm, GraphPlacementDefinition, GraphPlacementDefinition.patch { x(4) })
            commit(*edits.toTypedArray()).shouldBeCommitted()
            importedBy(set).shouldBeEmpty()

            imports(set, Imports(tags = setOf(Ref(shelf.money.id))))

            importedBy(set) shouldBe setOf(shelf.economy)
            importersOf(shelf.economy) shouldBe setOf(set)
        }
    }
}

private class Shelf(
    val dragon: SetupHandle<Book>,
    val guild: SetupHandle<Book>,
    val economy: SetupHandle<Book>,
    val party: SetupHandle<Book>,
    val utility: SetupHandle<Tag>,
    val money: SetupHandle<Tag>,
)

private fun RealmFixture.importedBy(importer: SetupHandle<Importer>): Set<SetupHandle<Book>> =
    readNow(ImportedBooks(importer.id.toSkir())).mapTo(linkedSetOf()) { SetupHandle(it.toResourceId()) }

private fun RealmFixture.importersOf(book: SetupHandle<Book>): Set<SetupHandle<Importer>> =
    readNow(ImportersOf(book.id.toSkir())).mapTo(linkedSetOf()) { SetupHandle(it.toResourceId()) }

private suspend fun RealmFixture.imports(
    importer: SetupHandle<Importer>,
    imports: Imports,
) {
    val at = ValueLocation.of(importer.id.toSkir()).field("imports")
    commit(EditIntent.createSetValue(at = at, value = encoder.encode(ImportsDefinition.id.use(), imports))).shouldBeCommitted()
}

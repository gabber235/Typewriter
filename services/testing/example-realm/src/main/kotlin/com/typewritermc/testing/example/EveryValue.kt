package com.typewritermc.testing.example

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.field
import com.typewritermc.authoring.root
import com.typewritermc.engine.pages.Definition
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.library.book
import com.typewritermc.library.color
import com.typewritermc.library.icon
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.panelCatalog
import com.typewritermc.realm.testing.startOf
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.setup
import com.typewritermc.types.Color
import com.typewritermc.types.Icon
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.of
import com.typewritermc.types.record
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.catalog.EditorCatalog
import skirout.editor.v1.catalog.PublishedType
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath

/** How many values stand in one row of a page. */
private const val COLUMNS = 6

/**
 * The published types a creator can hold a value of: every record, family and scalar that is no resource and needs no
 * type arguments.
 */
val EditorCatalog.valueTypes: List<PublishedType>
    get() {
        val resources = types.filter { it.searchKey != null }.map { it.definition.id }.toSet() + realmRoot
        return types
            .filter { it.definition.parameters.isEmpty() && it.definition.id !in resources }
            .filter {
                when (val shape = it.definition.representation) {
                    is RepresentationTemplate.RecordWrapper -> shape.value.form != RecordForm.OPEN
                    is RepresentationTemplate.ScalarWrapper -> true
                    else -> false
                }
            }
    }

/**
 * Writes one Definition of every value type into this Realm, holding what the Realm starts such a value with, on a page
 * for each letter: the place to see how the panel edits a type no other content uses.
 */
suspend fun RealmFixture.writeEveryValue() {
    val held = mutableMapOf<PublishedType, SetupHandle<Definition<Any?>>>()
    val pages =
        panelCatalog()
            .valueTypes
            .sortedBy { it.display.name }
            .groupBy {
                it.display.name
                    .first()
                    .uppercaseChar()
            }
    withSetup(
        setup("values") {
            library {
                books.book("values") {
                    title("Every kind of value")
                    icon(Icon.Iconify("material-symbols:category"))
                    color(Color(0xff00897bu))
                    pages.forEach { (letter, types) ->
                        this.pages.staticPage("values-$letter") {
                            name("$letter")
                            types.forEachIndexed { index, type ->
                                held[type] =
                                    elements.definition<Any?>("value-$letter-$index", type.definition.id.use()) {
                                        placement = GraphPlacement(x = index % COLUMNS * 5, y = index / COLUMNS * 2, width = 4)
                                        name(type.display.name)
                                        // Its start takes this place below.
                                        value(Var.Computed(Formula("")))
                                        handle
                                    }
                            }
                        }
                    }
                }
            }
        },
    )
    val starts =
        held.map { (type, definition) ->
            val id = definition.id.toSkir()
            val formula =
                resources
                    .getValue(id)
                    .fields
                    .first { it.name == "value" }
                    .value as DataValue.NamedWrapper
            EditIntent.createSetValue(
                at = ValueLocation(resource = id, path = ValuePath.root.field("value")),
                value =
                    DataValue.named(
                        VarValueDefinition.id.namedUse(formula.value.actualType.arguments),
                        DataValue.record("value" to startOf(type.definition.id.use())),
                    ),
            )
        }
    val saved = commit(*starts.toTypedArray())
    check(saved is CommitPreparedEditResponse.CommittedWrapper) { "The Realm refuses its own starting values: $saved" }
}

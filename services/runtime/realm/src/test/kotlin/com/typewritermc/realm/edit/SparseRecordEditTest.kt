package com.typewritermc.realm.edit

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.testkit.definitions
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.qualified
import com.typewritermc.types.record
import com.typewritermc.types.template
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

val SparseRecordEditTest by testSuite {
    test("editing a default record stores just the chosen field and clearing it restores the original record") {
        val page = TypeDefinitionId.qualified("test", "page")
        val style = TypeDefinitionId.qualified("test", "style")
        val id = ResourceId(value = "page")
        val original = AuthoringRecord.of(TypeSelection.of(page))
        val at = ValueLocation.of(id).field("style").field("title")
        val title = DataValue.StringValueWrapper("Dragon")

        fun styled(vararg fields: Pair<String, DataValue>) = DataValue.named(style.namedUse(), DataValue.record(*fields))
        val fallback = styled("title" to DataValue.StringValueWrapper("Welcome"), "color" to DataValue.StringValueWrapper("blue"))
        val types =
            definitions {
                record(style) {
                    field("title", ScalarKind.TEXT.template)
                    field("color", ScalarKind.TEXT.template)
                }
                record(page) { field("style", style.template(), fallback) }
            }
        RealmFixture.of(DefinitionCatalog(types), mapOf(id to original)).use { realm ->
            realm.views.capture().use { view ->
                view.root.facts.configuration(ValueLocation.of(id).field("style")) shouldBe TypeSelection.of(style)
            }
            realm.commit(EditIntent.createSetValue(at = at, value = title)).shouldBeCommitted()
            realm.views.capture().use { view ->
                view.root.resources[id] shouldBe AuthoringRecord.of(original.configuration, mapOf("style" to styled("title" to title)))
            }
            realm.commit(EditIntent.UnsetFieldWrapper(at)).shouldBeCommitted()
            realm.views.capture().use { view -> view.root.resources[id] shouldBe original }
        }
    }
}

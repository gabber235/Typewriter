package com.typewritermc.discovery

import com.typewritermc.configuration.CollectedConfiguration
import com.typewritermc.library.PageDefinition
import com.typewritermc.library.PageRules
import com.typewritermc.testkit.origin
import com.typewritermc.types.qualified
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId

val FieldDefaultsTest by testSuite {
    val page =
        (PageDefinition.declaration.representation as RepresentationTemplate.RecordWrapper)
            .value.fields
            .single { it.owner.name == "priority" }

    fun child(
        name: String,
        vararg parents: FieldDeclaration,
    ) = page.copy(
        owner = FieldOwner(definition = TypeDefinitionId.qualified("test", name), name = page.owner.name),
        overrides = parents.map { it.owner },
    )

    val left = child("left", page)
    val right = child("right", page)
    val both = child("both", left, right)
    val definitions =
        listOf(page, left, right, both).map {
            TypeDefinition.partial(
                id = it.owner.definition,
                representation = RepresentationTemplate.createRecord(fields = listOf(it), form = RecordForm.OPEN),
            )
        }

    fun defaults(vararg suppliers: FieldDeclaration) =
        FieldDefaults(
            definitions,
            suppliers.mapIndexed { index, field ->
                CollectedOwnedConfiguration(
                    OwnedConfiguration(origin("supplier$index"), field.owner.definition, PageRules.rules),
                    CollectedConfiguration(emptyList(), emptyList(), mapOf("priority" to DataValue.IntegerWrapper("0"))),
                )
            },
        )

    fun FieldDefaults.winner(): FieldOwner? {
        val record = apply(definitions.last()).representation as RepresentationTemplate.RecordWrapper
        return record.value.fields
            .single()
            .fallback
            ?.owner
    }

    test("a more specific initializer replaces an inherited fallback without running during collection") {
        var calls = 0
        val sources =
            FieldDefaults(
                definitions,
                listOf(
                    CollectedOwnedConfiguration(
                        OwnedConfiguration(origin("base"), page.owner.definition, PageRules.rules),
                        CollectedConfiguration(emptyList(), emptyList(), mapOf("priority" to DataValue.IntegerWrapper("0"))),
                    ),
                    CollectedOwnedConfiguration(
                        OwnedConfiguration(origin("child"), left.owner.definition, PageRules.rules),
                        CollectedConfiguration(emptyList(), emptyList(), initializers = mapOf("priority" to { ++calls })),
                    ),
                ),
            )
        sources.winner() shouldBe null
        calls shouldBe 0
        sources.initializers.getValue(both.owner).invoke() shouldBe 1
    }

    test("a diamond counts a shared fallback once") {
        defaults(page).winner() shouldBe page.owner
    }

    test("an override masks a more distant declaration reached through the other parent") {
        defaults(page, left).winner() shouldBe left.owner
    }

    test("unrelated defaults conflict even when their values agree") {
        val defaults = defaults(left, right)
        defaults.winner() shouldBe null
        val conflict = defaults.diagnostics.single()
        conflict.code shouldBe "ambiguous_field_default"
        conflict.affected shouldBe both.owner.definition
        conflict.origins.size shouldBe 2
    }

    test("a local declaration resolves the conflict") {
        defaults(left, right, both).winner() shouldBe both.owner
    }
}

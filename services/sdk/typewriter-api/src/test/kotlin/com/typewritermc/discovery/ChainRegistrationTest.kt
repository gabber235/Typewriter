package com.typewritermc.discovery

import com.typewritermc.authoring.GenericField
import com.typewritermc.authoring.field
import com.typewritermc.authoring.root
import com.typewritermc.testkit.origin
import com.typewritermc.types.qualified
import com.typewritermc.types.template
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.catalog.ChainField
import skirout.editor.v1.catalog.ChainInput
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.NamedTypeTemplate
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.ValuePath

/** What load keeps of what extensions say about chains. */
val ChainRegistrationTest by testSuite {
    val text = ScalarKind.TEXT.use
    val refusable = TypeDefinitionId.qualified("chain", "Refusable")

    fun links(
        owner: TypeDefinitionId,
        field: String = "triggers",
    ) = GenericField<Any>(owner, ValuePath.root.field(field), text.toTemplate())

    /** The board as a type below [refusable], which another artifact declares, with what [dynamics] register. */
    fun assemble(vararg dynamics: OwnedDynamic): CatalogAssembly {
        val openForm = RepresentationTemplate.createRecord(fields = emptyList(), form = RecordForm.OPEN)
        val open = emptyRecord(refusable).copy(representation = openForm)
        val board = boardDeclaration().copy(parents = listOf(NamedTypeTemplate(definition = refusable, arguments = emptyList())))
        return CatalogContributions(
            declarations = listOf(OwnedTypeDeclaration(OTHER_ARTIFACT, open), OwnedTypeDeclaration(BOARD_ARTIFACT, board)),
            dynamics = dynamics.toList(),
        ).assemble(CatalogAssemblyContext(CatalogGeneration(value = "chains")))
    }

    test("the realm and an engine find what an extension registers for a type, its own type parameters included") {
        val relation = RelationId(value = "triggers")
        val assembly =
            assemble(
                binder(BOARD_ARTIFACT) {
                    chains(relation)
                    begins(BIND_BOARD)
                    produces(links(BIND_BOARD)) {
                        field("chosen", boardParameter("V"))
                        field("note", text)
                        fieldsOf(boardParameter("V"))
                    }
                    afterChanges(links(BIND_BOARD, "refused"))
                    keeps(links(BIND_BOARD, "changes"), except = links(BIND_BOARD, "refused"))
                },
            )

        assembly.dynamics.failures shouldBe emptyList()
        assembly.dynamics.chains shouldBe
            ChainDeclarations(
                setOf(relation),
                setOf(BIND_BOARD),
                listOf(
                    LinkDeclaration(
                        BIND_BOARD,
                        "triggers",
                        listOf(
                            OutputDeclaration("chosen", TypeTemplate.ParameterWrapper(ParameterKey(owner = BIND_BOARD, index = 1))),
                            OutputDeclaration("note", text.toTemplate()),
                        ),
                        listOf(TypeTemplate.ParameterWrapper(ParameterKey(owner = BIND_BOARD, index = 1))),
                    ),
                ),
                setOf(LinkField(BIND_BOARD, "refused")),
                keep = setOf(KeepDeclaration(BIND_BOARD, "changes", "refused")),
            )
    }

    test("only the artifact that declares a type says how chains pass it") {
        val assembly =
            assemble(
                binder(OTHER_ARTIFACT) {
                    begins(BIND_BOARD)
                    produces(links(BIND_BOARD)) { field("note", text) }
                    afterChanges(links(BIND_BOARD))
                    keeps(links(BIND_BOARD, "changes"), except = links(BIND_BOARD, "refused"))
                },
            )

        assembly.dynamics.failures.map { it.code } shouldBe List(4) { "chain_foreign_type" }
        assembly.dynamics.chains shouldBe ChainDeclarations.NONE
    }

    test("a type cannot give a second output under a name the types above it already give on the same links") {
        val below =
            binder(BOARD_ARTIFACT) {
                produces(links(BIND_BOARD, "refused")) {
                    field("refusal", text)
                    field("cost", text)
                }
                produces(links(BIND_BOARD)) { field("refusal", text) }
            }
        val above = binder(OTHER_ARTIFACT) { produces(links(refusable, "refused")) { field("refusal", refusable.use()) } }
        val assembly = assemble(below, above)

        assembly.dynamics.failures.map { it.provider.origin to it.code } shouldBe listOf(BOARD_ARTIFACT to "duplicate_output")
        assembly.dynamics.chains.links
            .map { link -> Triple(link.definition, link.field, link.outputs.map { it.name to it.type }) } shouldBe
            listOf(
                Triple(refusable, "refused", listOf("refusal" to refusable.template())),
                Triple(BIND_BOARD, "refused", listOf("cost" to text.toTemplate())),
                Triple(BIND_BOARD, "triggers", listOf("refusal" to text.toTemplate())),
            )
    }

    test("an output of a type parameter the type does not have drops its provider") {
        val broken = origin("broken board", artifact = "test:board")
        val assembly = assemble(binder(broken) { produces(links(BIND_BOARD)) { field("chosen", boardParameter("W")) } })

        assembly.dynamics.failures.map { it.provider.origin to it.code } shouldBe listOf(broken to "dynamic_registration_failed")
        assembly.dynamics.chains.links shouldBe emptyList()
    }

    test("editors are told which inputs a type has, those what runs it needs among them") {
        val assembly =
            assemble(
                binder(BOARD_ARTIFACT) { takes(links(BIND_BOARD, "asked")) },
                binder(OTHER_ARTIFACT) { takes(BIND_BOARD, "protagonist", text) },
            )

        assembly.editorCatalog.chainInputs.run { lists to fixed } shouldBe
            (
                listOf(ChainField(definition = BIND_BOARD, field = "asked")) to
                    listOf(ChainInput(definition = BIND_BOARD, name = "protagonist", type = text))
            )
    }
}

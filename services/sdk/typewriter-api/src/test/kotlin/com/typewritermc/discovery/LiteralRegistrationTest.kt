package com.typewritermc.discovery

import com.typewritermc.types.qualified
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.TypeDefinitionId
import kotlin.reflect.KClass

private data class Gem(
    val name: String,
) {
    init {
        require(name.none(Char::isUpperCase)) { "Write `$name` in small letters." }
    }
}

private data class Foreign(
    val name: String,
)

private val GEM = TypeDefinitionId.qualified("gems", "Gem")

/** What load keeps of the values extensions let formulas write out. */
val LiteralRegistrationTest by testSuite {
    fun assemble(vararg dynamics: OwnedDynamic): CollectedDynamics {
        fun declaration(
            origin: ProviderOrigin,
            id: TypeDefinitionId,
            type: KClass<*>,
        ) = OwnedTypeDeclaration(origin, emptyRecord(id), nativeClass = type)
        return CatalogContributions(
            declarations =
                listOf(
                    declaration(BOARD_ARTIFACT, GEM, Gem::class),
                    declaration(OTHER_ARTIFACT, TypeDefinitionId.qualified("gems", "Foreign"), Foreign::class),
                ),
            dynamics = dynamics.toList(),
        ).assemble(CatalogAssemblyContext(CatalogGeneration(value = "literals"))).dynamics
    }

    fun CollectedDynamics.codes() = failures.map { it.provider.origin to it.code }

    test("a registered name reads the value it means, and says why another spelling means none") {
        val dynamics = assemble(binder(BOARD_ARTIFACT) { literals("mine", "gem", Gem::class, ::Gem) })

        dynamics.failures shouldBe emptyList()
        val gem = dynamics.literals.find("mine", "gem").shouldNotBeNull()
        gem.type shouldBe GEM
        gem.read("ruby") shouldBe WrittenLiteral.Value(Gem("ruby"))
        gem.read("Ruby") shouldBe WrittenLiteral.Refused("Write `Ruby` in small letters.")
        dynamics.literals.find("mine", "ore") shouldBe null
    }

    test("the first value written under a name stays, and only the artifact that declares a type writes its values") {
        val dynamics =
            assemble(
                binder(BOARD_ARTIFACT) {
                    literals("mine", "gem", Gem::class, ::Gem)
                    literals("mine", "gem", Gem::class) { Gem("other") }
                    literals("mine", "foreign", Foreign::class, ::Foreign)
                    literals("mine", "text", String::class) { it }
                },
            )

        dynamics.codes() shouldBe
            listOf("duplicate_literal", "literal_foreign_type", "literal_unknown_type").map { BOARD_ARTIFACT to it }
        dynamics.literals
            .find("mine", "gem")
            .shouldNotBeNull()
            .read("ruby") shouldBe WrittenLiteral.Value(Gem("ruby"))
        dynamics.literals.find("mine", "foreign") shouldBe null
    }
}

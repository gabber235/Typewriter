package com.typewritermc.engine.paper

import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.engine.minecraft.space.World
import com.typewritermc.engine.minecraft.space.WorldPointDefinition
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.booleanUse
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.formulas
import com.typewritermc.realm.testing.serve
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.types.floatScalar
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.FloatWidth
import skirout.editor.v1.type_catalog.TypeUse
import java.nio.file.Path

/** The Minecraft capability's artifact, whose types and formula functions a Realm loads beside the core pages. */
private val minecraft =
    GeneratedProviderArtifact(
        ArtifactId("typewritermc:minecraft"),
        Path.of(
            World::class.java.protectionDomain.codeSource.location
                .toURI(),
        ),
    )

private val spatialCatalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore, minecraft))

private val double: TypeUse = floatScalar(FloatWidth.SIXTY_FOUR).use

/** The places every formula here is about: two in one world, one of them with a facing, and one in another world. */
private val PLACES =
    """
    let here = Location(world("overworld"), 0.0, 64.0, 0.0)
    let there = Location(world("overworld"), 3.0, 64.0, 4.0)
    let elsewhere = Location(world("the_nether"), 3.0, 64.0, 4.0)
    let standing = here.with(rotation(90.0, 0.0))
    """.trimIndent() + "\n"

/** A formula over the [PLACES], the type it is checked at and what it gives. */
private data class Case(
    val source: String,
    val type: TypeUse,
    val answer: Any?,
)

/** Checks and evaluates every one of [cases] as the formula of a Definition on a Realm that has the capability. */
private suspend fun shouldAnswer(cases: List<Case>) {
    val page =
        setup("spatial-formulas") {
            formulaPage { cases.forEachIndexed { index, case -> formula("case$index", case.type, PLACES + case.source) } }
        }
    withSetup(page, catalog = spatialCatalog) { demo ->
        cases.forEachIndexed { index, case ->
            withClue(case.source) {
                errorCodesOn(demo.named("case$index")).shouldBeEmpty()
                formulas.value(demo.named("case$index")) shouldBe case.answer
            }
        }
    }
}

// The Kotlin compiler picks the overloads in the capability's own tests. These run the same functions as formulas, so
// the formula checker picks them, over the types and functions the capability's code generation declares.
val SpatialFormulaTest by testSuite {
    test("formulas pick the spatial overload of the types they are given") {
        shouldAnswer(
            listOf(
                Case("there.distance(here) ?: -1.0", double, 5.0),
                Case("standing.distance(there) ?: -1.0", double, 5.0), // a facing does not matter for a distance
                Case("elsewhere.distance(here) ?: -1.0", double, -1.0),
                Case("elsewhere.vector.distance(here.vector)", double, 5.0),
                Case("(there - Vec3(1.0, 0.0, 0.0)).location.x", double, 2.0), // a place moved by an offset is a place
                Case("(there - here)?.x ?: -1.0", double, 3.0), // the way between two places is an offset
                Case("(elsewhere - here)?.x ?: -1.0", double, -1.0),
                Case("standing.lookAt(Vec3(0.0, 64.0, 5.0)).pose.z", double, 0.0),
                Case("elsewhere.lookAt(here) == null", booleanUse, true),
            ),
        )
    }

    test("a function over any spatial type gives back the type it was given") {
        shouldAnswer(
            listOf(
                Case("standing.add(y = 2.0).pose.y", double, 66.0), // only a Position has a pose
                Case("Vec3(1.0, 2.0, 3.0).add(x = 1.0).dot(Vec3(1.0, 0.0, 0.0))", double, 2.0),
                Case("[standing, standing.add(x = 3.0)].nearest(there)?.pose?.x ?: -1.0", double, 3.0),
                Case("[here, elsewhere].nearest(there)?.x ?: -1.0", double, 0.0), // the closest one is in another world
                Case("[Vec3(0.0, 0.0, 0.0), Vec3(2.0, 0.0, 0.0)].nearest(Vec3(3.0, 0.0, 0.0))?.x ?: -1.0", double, 2.0),
            ),
        )
    }

    test("a field for any place takes one with a facing and one without, and no bare coordinates") {
        val place = WorldPointDefinition.id.use()
        val page =
            setup("spatial-places") {
                formulaPage {
                    formula("bare", place, PLACES + "here.add(x = 8.0)")
                    formula("facing", place, PLACES + "standing.withYaw(-90.0)")
                    formula("coordinates", place, PLACES + "here.vector")
                }
            }

        withSetup(page, catalog = spatialCatalog) { demo ->
            serve(emptyList(), emptyMap())
            errorCodesOn(demo.named("bare")).shouldBeEmpty()
            errorCodesOn(demo.named("facing")).shouldBeEmpty()
            errorCodesOn(demo.named("coordinates")) shouldContain "formula_type_mismatch"
        }
    }

    test("a place does not pass for bare coordinates, so no formula loses its world unnoticed") {
        val page =
            setup("spatial-refusals") {
                formulaPage {
                    formula("mixed", double, PLACES + "here.distance(Vec3(3.0, 64.0, 4.0)) ?: -1.0")
                    formula("bare", double, PLACES + "Vec3(3.0, 64.0, 4.0).distance(here)")
                }
            }

        withSetup(page, catalog = spatialCatalog) { demo ->
            errorCodesOn(demo.named("mixed")) shouldContain "formula_type_mismatch"
            errorCodesOn(demo.named("bare")) shouldContain "formula_type_mismatch"
        }
    }
}

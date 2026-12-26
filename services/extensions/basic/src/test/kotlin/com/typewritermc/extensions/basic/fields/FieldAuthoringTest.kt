package com.typewritermc.extensions.basic.fields

import com.typewritermc.authoring.root
import com.typewritermc.discovery.GENERATED_PROVIDER_INDEX_PATH
import com.typewritermc.discovery.GeneratedProviderIndex
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.discovery.GeneratedTypeProvider
import com.typewritermc.discovery.ProviderOrigin
import com.typewritermc.discovery.contributionKey
import com.typewritermc.engine.minecraft.item.ItemDefinition
import com.typewritermc.engine.minecraft.item.MinecraftItemDefinition
import com.typewritermc.engine.minecraft.space.BlockLocationDefinition
import com.typewritermc.engine.minecraft.space.LocationDefinition
import com.typewritermc.engine.minecraft.space.Position
import com.typewritermc.engine.minecraft.space.PositionDefinition
import com.typewritermc.engine.minecraft.space.RotationDefinition
import com.typewritermc.engine.minecraft.space.World
import com.typewritermc.engine.minecraft.space.WorldPointDefinition
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.ContributionName
import com.typewritermc.imprint.ContributionSourceId
import com.typewritermc.imprint.ProducerId
import com.typewritermc.presentation.DefaultPresentationRuntime
import com.typewritermc.presentation.PresentationBuildBinding
import com.typewritermc.presentation.PresentationProvider
import com.typewritermc.presentation.allNodes
import com.typewritermc.presentation.presentationTemplate
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.DefaultCheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.template
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.action.EditorAction
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DeclarationOwner
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.ValuePath
import java.util.Collections

/** What a creator can fill a place or an item with from the game. */
val FieldAuthoringTest by testSuite {
    val runtime = DefaultPresentationRuntime()
    val catalog =
        DefaultCheckedCatalog(
            CatalogGeneration(value = "field actions"),
            StandardTypes.definitions + generatedTypes(),
        )

    /** Every event [view] offers for a value of [type], the primary one first, each with the place it fills. */
    fun offered(
        view: PresentationProvider,
        type: GeneratedTypeProvider,
    ): List<Pair<Any, ExpressionNode>> {
        val checked = (catalog.resolve(type.definition.id.use()) as Resolution.Ready).value
        val button =
            view
                .build(PresentationBuildBinding(checked.presentationTemplate(), PresentationRole.INSPECTOR))
                .layout
                .allNodes()
                .mapNotNull { it.element as? PresentationElement.ButtonWrapper }
                .single()
                .value
        return (listOf(button.action) + button.secondary.map { it.action }).map { action ->
            val emitted = (action as EditorAction.EmitWrapper).value
            emitted.event to emitted.fields.single { it.name == "into" }.value
        }
    }

    val views =
        listOf(
            Triple(
                PositionDefinition,
                FieldAuthoring_positionView_Provider(runtime),
                listOf(UsePositionDefinition, UseCentredPositionDefinition, UseTargetedTopDefinition),
            ),
            Triple(
                LocationDefinition,
                FieldAuthoring_locationView_Provider(runtime),
                listOf(UseLocationDefinition, UseTargetedCentreDefinition),
            ),
            Triple(
                BlockLocationDefinition,
                FieldAuthoring_blockView_Provider(runtime),
                listOf(UseTargetedBlockDefinition, UseBlockAtFeetDefinition),
            ),
            Triple(RotationDefinition, FieldAuthoring_rotationView_Provider(runtime), listOf(UseRotationDefinition)),
        )
    for ((type, view, expected) in views) {
        test("a ${type.name} field offers ${expected.joinToString { it.name.orEmpty() }}, each for the whole value") {
            val actions = offered(view, type)

            actions.map { it.first } shouldBe expected.map { it.definition.id }
            for ((_, place) in actions) {
                val bound = (place as ExpressionNode.BoundPathWrapper).value
                bound.input.path shouldBe ValuePath.root
                bound.type shouldBe type.definition.id.template()
            }
        }
    }

    test("a field of any place offers the fills of a position and a location, and plain fields for the kind it holds") {
        FieldAuthoring_positionFields_Provider(runtime).descriptor(origin("positionFields"))
        FieldAuthoring_locationFields_Provider(runtime).descriptor(origin("locationFields"))

        val view = FieldAuthoring_worldPointView_Provider(runtime)
        offered(view, WorldPointDefinition).map { (event, place) ->
            val bound = (place as ExpressionNode.BoundPathWrapper).value
            bound.input.path shouldBe ValuePath.root
            event to bound.type
        } shouldBe
            listOf(
                UsePositionDefinition.id to PositionDefinition.id.template(),
                UseCentredPositionDefinition.id to PositionDefinition.id.template(),
                UseTargetedTopDefinition.id to PositionDefinition.id.template(),
                UseLocationDefinition.id to LocationDefinition.id.template(),
                UseTargetedCentreDefinition.id to LocationDefinition.id.template(),
            )

        val checked = (catalog.resolve(WorldPointDefinition.id.use()) as Resolution.Ready).value
        view
            .build(PresentationBuildBinding(checked.presentationTemplate(), PresentationRole.INSPECTOR))
            .layout
            .allNodes()
            .mapNotNull { it.element as? PresentationElement.PolymorphicInputWrapper }
            .single()
            .value.concreteTypes
            .map { it.concreteType } shouldBe listOf(PositionDefinition.id.use(), LocationDefinition.id.use())
    }

    test("a field of any item and one of game items alone both offer copies of either hand, with or without defaults") {
        for (type in listOf(ItemDefinition, MinecraftItemDefinition)) {
            val actions = offered(FieldAuthoring_itemView_Provider(runtime), type)

            actions.map { it.first } shouldBe
                listOf(
                    UseHeldItemDefinition.id,
                    UseHeldItemWithDefaultsDefinition.id,
                    UseOffhandItemDefinition.id,
                    UseOffhandItemWithDefaultsDefinition.id,
                )
            for ((_, place) in actions) {
                val bound = (place as ExpressionNode.BoundPathWrapper).value
                bound.input.path shouldBe ValuePath.root
                bound.type shouldBe MinecraftItemDefinition.id.template()
            }
        }
    }

    test("the middle of the player's block keeps their height and facing, also below zero") {
        Position(World("minecraft:overworld"), -0.2, 64.5, 3.9, 90f, -10f).centred shouldBe
            Position(World("minecraft:overworld"), -0.5, 64.5, 3.5, 90f, -10f)
    }
}

/** Where the view [name] comes from, which a view that names it needs to know first. */
private fun origin(name: String) =
    ProviderOrigin(
        owner =
            DeclarationOwner(
                source =
                    contributionKey(
                        source = ContributionSourceId("test"),
                        sourcePart = "capabilityMinecraft",
                        producer = ProducerId("test"),
                        name = ContributionName(name),
                    ),
                localIdentity = name,
            ),
        artifact = ArtifactId("typewritermc:basic"),
        sourcePart = "capabilityMinecraft",
    )

/** Every type this extension and what it builds on declare, without the part that needs Paper. */
private fun generatedTypes() =
    Collections
        .list(requireNotNull(Thread.currentThread().contextClassLoader).getResources(GENERATED_PROVIDER_INDEX_PATH))
        .flatMap { index -> index.openStream().bufferedReader().use { GeneratedProviderIndex.parse(it.readText()) } }
        .filter { it.kind == GeneratedProviderKind.Type && it.sourcePart != "enginePaper" }
        .map { it.providerClass }
        .distinct()
        .map { (Class.forName(it).getField("INSTANCE").get(null) as GeneratedTypeProvider).definition }
        .distinctBy(TypeDefinition::id)

package com.typewritermc.extensions.basic.fields

import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemDefinition
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.MinecraftItemDefinition
import com.typewritermc.engine.minecraft.space.BlockLocationDefinition
import com.typewritermc.engine.minecraft.space.Location
import com.typewritermc.engine.minecraft.space.LocationDefinition
import com.typewritermc.engine.minecraft.space.Position
import com.typewritermc.engine.minecraft.space.PositionDefinition
import com.typewritermc.engine.minecraft.space.RotationDefinition
import com.typewritermc.engine.minecraft.space.WorldPoint
import com.typewritermc.engine.minecraft.space.WorldPointDefinition
import com.typewritermc.expression.literal
import com.typewritermc.presentation.AppliedPresentation
import com.typewritermc.presentation.EditorContext
import com.typewritermc.presentation.emit
import com.typewritermc.presentation.narrowedTo

/** Below the priority of a view that stands on its own, so nothing picks it but the view that names it. */
private const val WITHIN_ANOTHER_VIEW = -1

/**
 * How a creator fills a place or an item from the player they chose, wherever a field holds one. The fields below the
 * button stay, so a value can also be typed or changed after.
 *
 * `Vec3`, `BlockVec` and `Pose` have no button: such a value may be an offset, which where a player stands says nothing about.
 */
object FieldAuthoring : Authoring {
    val positionView =
        PositionDefinition.presentation {
            val player = context.read(EditorContext.targetProtagonist)
            button(literal("Use player position"), emit(UsePositionAction(player, boundPath()))) {
                secondary(
                    id = "centred",
                    icon = literal("mdi:image-filter-center-focus"),
                    label = literal("Use the middle of the player's block"),
                    action = emit(UseCentredPositionAction(player, boundPath())),
                )
                secondary(
                    id = "targeted",
                    icon = literal("mdi:crosshairs-gps"),
                    label = literal("Use the top of the block the player looks at"),
                    action = emit(UseTargetedTopAction(player, boundPath())),
                )
            }
            remainingFields()
        }

    val locationView =
        LocationDefinition.presentation {
            val player = context.read(EditorContext.targetProtagonist)
            button(literal("Use player location"), emit(UseLocationAction(player, boundPath()))) {
                secondary(
                    id = "targeted",
                    icon = literal("mdi:crosshairs-gps"),
                    label = literal("Use the middle of the block the player looks at"),
                    action = emit(UseTargetedCentreAction(player, boundPath())),
                )
            }
            remainingFields()
        }

    /** A position without the button, for a field that offers it for every kind of place. */
    val positionFields = PositionDefinition.presentation(priority = WITHIN_ANOTHER_VIEW) { remainingFields() }

    /** As [positionFields], for a location. */
    val locationFields = LocationDefinition.presentation(priority = WITHIN_ANOTHER_VIEW) { remainingFields() }

    val worldPointView =
        WorldPointDefinition.presentation {
            val player = context.read(EditorContext.targetProtagonist)
            // The value a server gives also chooses the kind, so an empty field takes either in one press.
            val position = boundPath().narrowedTo<WorldPoint, Position>(PositionDefinition.use)
            val location = boundPath().narrowedTo<WorldPoint, Location>(LocationDefinition.use)
            button(literal("Use player position"), emit(UsePositionAction(player, position))) {
                secondary(
                    id = "centred",
                    icon = literal("mdi:image-filter-center-focus"),
                    label = literal("Use the middle of the player's block"),
                    action = emit(UseCentredPositionAction(player, position)),
                )
                secondary(
                    id = "targeted",
                    icon = literal("mdi:crosshairs-gps"),
                    label = literal("Use the top of the block the player looks at"),
                    action = emit(UseTargetedTopAction(player, position)),
                )
                secondary(
                    id = "location",
                    icon = literal("mdi:map-marker-outline"),
                    label = literal("Use where the player stands, without a facing"),
                    action = emit(UseLocationAction(player, location)),
                )
                secondary(
                    id = "targeted-centre",
                    icon = literal("mdi:cube-scan"),
                    label = literal("Use the middle of the block the player looks at"),
                    action = emit(UseTargetedCentreAction(player, location)),
                )
            }
            value {
                polymorphicInput {
                    form(AppliedPresentation(PositionDefinition.use, positionFields), literal("Position"))
                    form(AppliedPresentation(LocationDefinition.use, locationFields), literal("Location"))
                }
            }
        }

    val blockView =
        BlockLocationDefinition.presentation {
            val player = context.read(EditorContext.targetProtagonist)
            button(literal("Use targeted block"), emit(UseTargetedBlockAction(player, boundPath()))) {
                secondary(
                    id = "feet",
                    icon = literal("mdi:shoe-print"),
                    label = literal("Use the block at the player's feet"),
                    action = emit(UseBlockAtFeetAction(player, boundPath())),
                )
            }
            remainingFields()
        }

    val rotationView =
        RotationDefinition.presentation {
            val player = context.read(EditorContext.targetProtagonist)
            button(literal("Use player rotation"), emit(UseRotationAction(player, boundPath())))
            remainingFields()
        }

    val itemView =
        ItemDefinition.presentation {
            val player = context.read(EditorContext.targetProtagonist)
            // A server copies any stack as the game's own item, also for a field that takes no other kind.
            val copy = boundPath().narrowedTo<Item, MinecraftItem>(MinecraftItemDefinition.use)
            button(literal("Use held item"), emit(UseHeldItemAction(player, copy))) {
                secondary(
                    id = "held-defaults",
                    icon = literal("mdi:hand-back-right"),
                    label = literal("Use the held item and write out its defaults"),
                    action = emit(UseHeldItemWithDefaultsAction(player, copy)),
                )
                secondary(
                    id = "offhand",
                    icon = literal("mdi:hand-back-left-outline"),
                    label = literal("Use the item in the player's offhand"),
                    action = emit(UseOffhandItemAction(player, copy)),
                )
                secondary(
                    id = "offhand-defaults",
                    icon = literal("mdi:hand-back-left"),
                    label = literal("Use the item in the player's offhand and write out its defaults"),
                    action = emit(UseOffhandItemWithDefaultsAction(player, copy)),
                )
            }
            value {
                // No kinds are named, so an item form a plugin adds can be chosen too.
                polymorphicInput {
                    placeholder("Choose a kind of item")
                    searchHint("Search kinds of items")
                }
            }
        }
}

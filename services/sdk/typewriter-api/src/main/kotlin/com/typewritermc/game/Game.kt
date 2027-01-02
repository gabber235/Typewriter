package com.typewritermc.game

import com.typewritermc.authoring.CompilationUnit
import com.typewritermc.authoring.RealmRootDraftType
import com.typewritermc.authoring.RealmRootFields
import com.typewritermc.authoring.RealmSection
import com.typewritermc.authoring.bind
import com.typewritermc.authoring.orNull
import com.typewritermc.events.Overridable
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Holds
import com.typewritermc.formula.OneValue
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.Var
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.types.DeletionPolicy
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Owning
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.RelationDeletePolicy
import com.typewritermc.types.Type
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.toSkir
import com.typewritermc.types.use

/** The section of the realm with what the game itself has a value for, which belongs to no book. The realm creates its single instance. */
@TypewriterType(id = "6f0c1d52a7e84b3f9c25d1e0b48a7613")
@TypewriterDisplay(
    name = "Game",
    description = "Use values from Minecraft, like the weather a player sees, in any book.",
    icon = "material-symbols:sports-esports",
    color = "#43A047",
)
data class Game(
    val values: List<Ref<GameValues.Game, GameValue>> = emptyList(),
) : RealmSection,
    CompilationUnit

/**
 * Something the game itself has a value for, such as the weather a player sees. Formulas of every book read it by its
 * [name], overrides change it, and nothing can write it. An engine makes a player see what the overrides give through
 * [com.typewritermc.live.Shown].
 *
 * The realm creates one instance of every concrete type, so each field needs a default. A creator changes none of them, and
 * when an extension changes a default the realm takes that over on its next start.
 *
 * ```kotlin
 * @TypewriterType(id = "...")
 * @TypewriterDisplay(name = "Weather", description = "The weather a player sees", icon = "mdi:weather-rainy")
 * data class PlayerWeather(
 *     override val name: String = "weather",
 *     override val keys: List<Parameter> = FOR_A_PLAYER,
 *     override val holds: OneValue<Weather> = ownOf("ownWeather"),
 * ) : GameValue
 * ```
 */
@TypewriterRecordContract
interface GameValue : Overridable {
    /**
     * The type of the value, with a formula that gives what the game itself says while nothing overrides it. A thing of the
     * game declares it as a [OneValue] of its own type, since a Kotlin value forgets which that is.
     */
    override val holds: Holds
}

/** A [GameValue] whose end a player notices at once, such as being free to walk again. Others show on for half a second. */
@Target(AnnotationTarget.CLASS)
annotation class EndsAtOnce

@ReferenceContract("0b7f3a94c2d54e6182f6b95e7d3c08a1")
interface GameValuesContract : Owning {
    @DeletionPolicy(RelationDeletePolicy.CASCADE)
    interface Game : One<com.typewritermc.game.Game>

    interface Value : Many<GameValue>
}

/** The keys of something every player has one of. */
val FOR_A_PLAYER: List<Parameter> = listOf(Parameter("protagonist", Type(ProtagonistDefinition.id.use())))

/** Holds what the live value called [live] of the player says. */
fun <T> ownOf(live: String): OneValue<T> = OneValue(Var.Computed(Formula("protagonist.$live")))

/** What formulas read of the game, and its names in every book. */
@TypewriterDynamicProvider
object GameDynamic : DynamicProvider {
    override fun Dynamics.register() {
        each(GameValueDraftType) { given(GameValueFields.holds, GameValueFields.keys) }
        each(RealmRootDraftType) { root ->
            scopeContents { each(RealmRootFields.sections.bind(root.id)) { section -> include(section.target.toSkir()) } }
        }
        each(GameDraftType) { game ->
            scopeContents {
                each(GameFields.values.bind(game.id)) { value ->
                    read(GameValueFields.name.bind(value.target)).orNull()?.let { resource(it, value.target.toSkir()) }
                }
            }
        }
    }
}

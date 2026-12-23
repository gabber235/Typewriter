package com.typewritermc.events

import com.typewritermc.authoring.root
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Keys
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredReads
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.storedRuleProviders
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ValuePath
import kotlin.reflect.typeOf

val StoredProvidersTest by testSuite {
    test("a composed provider reads the record for its joined identity and retains known absence") {
        val player = Protagonist(PrincipalId("minecraft", "player"))
        val shape = UnitStoredShape()
        val row = UnitStored(player)
        val reader =
            object : StoredReads {
                override fun peek(place: Place): RuleAnswer<Stored?> =
                    RuleAnswer.Ready(
                        if (place ==
                            shape.address(shape.keys(row))
                        ) {
                            row
                        } else {
                            null
                        },
                    )

                override suspend fun read(place: Place): Stored? =
                    when (val answer = peek(place)) {
                        is RuleAnswer.Ready -> answer.value
                        RuleAnswer.Pending -> error("The unit source is already loaded")
                    }
            }
        val provider =
            object : RuleProvider {
                override val id = "label"
                override val inputs = listOf(RuleInput("row", typeOf<UnitStored?>()))
                override val result = typeOf<String>()

                override suspend fun resolve(values: List<Any?>): Any = if (values.single() == null) "absent" else "present"
            }
        val plan =
            RuleBindings(storedRuleProviders(listOf(shape)) + provider).link(
                listOf(RuleInput("label", typeOf<String>())),
                listOf(RuleSlot("player", typeOf<Protagonist>()), StoredReads.slot),
                use = RuleUse.Maintained,
            )
        plan.resolve(mapOf("player" to player, StoredReads.slot.name to reader)) shouldBe listOf("present")
        plan.resolve(mapOf("player" to Protagonist(PrincipalId("minecraft", "other")), StoredReads.slot.name to reader)) shouldBe
            listOf("absent")
    }
}

private data class UnitStored(
    val player: Protagonist,
) : Stored

private class UnitStoredShape : StoredShape<UnitStored> {
    override val type = typeOf<UnitStored>()
    override val declaration = Declaration.Declared("unit")
    override val inputs = listOf(RuleInput("player", typeOf<Protagonist>()))

    override fun keys(value: UnitStored): Keys = mapOf("player" to Owner.One(value.player))

    override fun address(keys: Keys) = Place(declaration, keys, ValuePath.root)
}

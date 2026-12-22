package com.typewritermc.testing.gamebridge

import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.book
import com.typewritermc.formula.Var
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.StoredCodec
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import skirout.editor.v1.type_catalog.DataValue
import java.nio.file.Files
import kotlin.io.path.readLines

val StoredBooleanLogTest by testSuite {
    test("a game gate is acknowledged only when its value is applied and ready for its current lifetime") {
        val publication = FormulaPublication(book("00000000-0000-0000-0000-000000000003", Var.Value(true))).content().values
        val codec = StoredCodec(publication.catalog, publication.bindings)
        val player = Protagonist(PrincipalId("minecraft", "00000000-0000-0000-0000-000000000001"))
        val gate = ResourceIdentity<Variable<Protagonist, Boolean>>(ResourceId("00000000-0000-0000-0000-000000000002"))
        val place = codec.wire(variableValue(gate, player).place)
        val owner = codec.encode(player)
        val file = Files.createTempDirectory("game-gates").resolve("stored-values")
        val log = StoredBooleanLog(file)
        val ready = StoredView(mapOf(place to DataValue.BooleanWrapper(true)), mapOf(owner to "first"), 0, true)
        log.applied(codec, ready.copy(ready = false, lifetimes = mapOf(owner to "offline")))
        log.applied(codec, ready)
        log.applied(codec, ready)
        log.applied(codec, ready.copy(values = mapOf(place to DataValue.BooleanWrapper(false)), pending = setOf(place)))
        file.readLines() shouldContainExactly listOf("${player.principal.id}\t${gate.resource.value}\tfirst\ttrue")
        val renewed = ready.copy(lifetimes = mapOf(owner to "next"))
        log.applied(codec, renewed)
        log.applied(codec, renewed.copy(values = emptyMap()))
        file.readLines() shouldContainExactly
            listOf(
                "${player.principal.id}\t${gate.resource.value}\tfirst\ttrue",
                "${player.principal.id}\t${gate.resource.value}\tnext\ttrue",
                "${player.principal.id}\t${gate.resource.value}\tnext\tfalse",
            )
    }
}

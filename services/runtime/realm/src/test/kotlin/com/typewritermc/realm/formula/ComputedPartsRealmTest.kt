@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.boundCollectionPath
import com.typewritermc.authoring.boundPath
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.mapKey
import com.typewritermc.authoring.of
import com.typewritermc.engine.pages.StaticEntryDefinition
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.realm.authoring.CapturedAuthoringReads
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.commitDefinition
import com.typewritermc.realm.testing.computedVar
import com.typewritermc.realm.testing.definitionValueUse
import com.typewritermc.realm.testing.entryRef
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.expectRefused
import com.typewritermc.realm.testing.formulas
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.listType
import com.typewritermc.realm.testing.listValue
import com.typewritermc.realm.testing.made
import com.typewritermc.realm.testing.mapType
import com.typewritermc.realm.testing.mapValue
import com.typewritermc.realm.testing.plainType
import com.typewritermc.realm.testing.plainValueLocation
import com.typewritermc.realm.testing.plainVar
import com.typewritermc.realm.testing.publicationBlockersByResource
import com.typewritermc.realm.testing.publishToEngine
import com.typewritermc.realm.testing.record
import com.typewritermc.realm.testing.setType
import com.typewritermc.realm.testing.setValue
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.staticPage
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.undoReceipt
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.types.integer
import com.typewritermc.types.namedUse
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation

/** A formula that gives a part of a saved plain value, from the edit that sets it to the engine that reads it. */
val ComputedPartsRealmTest by testSuite {
    val one = DataValue.integer(1)
    val two = DataValue.integer(2)

    test("a formula set into one item of a saved list is checked, published and undone") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val holder = commitDefinition("holder", plainType(listType(intUse))) { plainVar(it.use, listValue(intUse, one, two)) }.created()
            val saved = record(holder)
            val second = plainValueLocation(holder).item(ItemId(value = "item-1"))

            val change = made(EditIntent.createSetValue(at = second, value = computedVar(intUse, "1 + 2")))

            errorCodesOn(holder).shouldBeEmpty()
            formulas.value(holder) shouldBe listOf(1, 3)
            publicationBlockersByResource()[holder] shouldBe null
            publishToEngine().execution.read(ValueLocation.of(holder).field("value")) shouldBe listOf(1, 3)

            undo(change).undoReceipt()
            record(holder) shouldBe saved
        }
    }

    test("a formula is refused in a field outside a Var, and where it gives another type than the part has") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val holder = commitDefinition("holder", plainType(listType(intUse))) { plainVar(it.use, listValue(intUse, one)) }.created()
            val name = ValueLocation.of(holder).field("name")
            val first = plainValueLocation(holder).item(ItemId(value = "item-0"))

            expectRefused(EditIntent.createSetValue(at = name, value = computedVar(textUse, "\"smith\""))).map { it.location } shouldBe
                listOf(name)
            expectRefused(EditIntent.createSetValue(at = first, value = computedVar(textUse, "\"smith\""))).map { it.location } shouldBe
                listOf(first)
        }
    }

    test("a broken formula inside a plain value has its finding at that formula") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val holder =
                commitDefinition("holder", plainType(listType(intUse))) {
                    plainVar(it.use, listValue(intUse, one, computedVar(intUse, "1 / 0")))
                }.created()

            settle()
            val finding = errorsOn(holder).single()
            finding.code shouldBe "formula_failed"
            finding.primary shouldBe plainValueLocation(holder).item(ItemId(value = "item-1")).field("formula")
        }
    }

    test("a formula that repeats an element or a key has one finding there, and its readers have none") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val set =
                commitDefinition("numbers", plainType(setType(intUse))) {
                    plainVar(it.use, setValue(intUse, two, computedVar(intUse, "1 + 1")))
                }.created()
            val map =
                commitDefinition("odds", plainType(mapType(intUse, intUse))) {
                    plainVar(it.use, mapValue(intUse, intUse, two to one, computedVar(intUse, "1 + 1") to one))
                }.created()
            val reader =
                commitDefinition("reader", plainType(intUse)) {
                    computedVar(it.use, "odds.size", mapOf("odds" to map))
                }.created()

            settle()
            errorsOn(set).map { it.code to it.primary } shouldBe
                listOf("formula_repeated_key" to plainValueLocation(set).item(ItemId(value = "item-1")))
            errorsOn(map).map { it.code to it.primary } shouldBe
                listOf("formula_repeated_key" to plainValueLocation(map).item(ItemId(value = "row-1")).mapKey())
            errorCodesOn(reader).shouldBeEmpty()
        }
    }

    test("a formula may give a reference, but not what a page holds") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val element =
                PageElements.Page.Definition.id
                    .namedUse(listOf(StaticEntryDefinition.id.use()))
                    .use

            suspend fun codesOfPart(type: TypeUse) =
                errorCodesOn(
                    commitDefinition("holder", plainType(listType(type))) {
                        plainVar(it.use, listValue(type, computedVar(type, "missing")))
                    }.created(),
                )

            codesOfPart(element) shouldContain "formula_computed_owner"
            codesOfPart(entryRef) shouldNotContain "formula_computed_owner"
        }
    }

    test("a check reading a value has none while a formula gives a part of it, and names that part") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val ints = listType(intUse)
            val holder =
                commitDefinition("holder", plainType(ints)) { plainVar(it.use, listValue(intUse, one, computedVar(intUse, "2"))) }.created()
            val value = plainValueLocation(holder)
            val second = value.item(ItemId(value = "item-1"))

            views.capture().use { lease ->
                val reads = CapturedAuthoringReads(lease.root)
                reads.read(boundPath<List<Int>>(value, ints)) shouldBe Availability.Unavailable(listOf(second))
                reads.read(boundPath<Int>(second, intUse)) shouldBe Availability.Unavailable(listOf(second))
                reads.read(boundPath<Int>(value.item(ItemId(value = "item-0")), intUse)) shouldBe Availability.Available(1)
                val whole = boundPath<Var<List<Int>, DefinitionScope>>(ValueLocation.of(holder).field("value"), definitionValueUse(ints))
                val held = reads.read(whole)
                (held as Availability.Available).value.shouldBeInstanceOf<Var.Mixed<List<Int>, DefinitionScope>>()
                reads.health().failures.isEmpty() shouldBe true
            }
        }
    }

    test("a check reading inside what a formula gives has no value, and names the formula") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val nested = listType(listType(intUse))
            val holder =
                commitDefinition("holder", plainType(nested)) {
                    plainVar(it.use, listValue(listType(intUse), computedVar(listType(intUse), "missing")))
                }.created()
            val first = plainValueLocation(holder).item(ItemId(value = "item-0"))

            views.capture().use { lease ->
                val reads = CapturedAuthoringReads(lease.root)
                reads.members(boundCollectionPath(first)) shouldBe emptyList()
                reads.read(boundPath<Int>(first.item(ItemId(value = "item-0")), intUse)) shouldBe Availability.Unavailable(listOf(first))
                reads.health().missing shouldContain first
                reads.health().failures.isEmpty() shouldBe true
            }
        }
    }
}

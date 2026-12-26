package com.typewritermc.formula

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.complete
import com.typewritermc.expression.compact
import com.typewritermc.expression.compactValue
import com.typewritermc.expression.requireKeys
import com.typewritermc.testkit.ready
import com.typewritermc.testkit.repositoryFixture
import com.typewritermc.types.catalog.DefaultCheckedCatalog
import com.typewritermc.types.requireValid
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.io.path.readText

/**
 * Runs the shared recursive Var fixture (skir-src/editor/v1/fixtures/recursive_var_conformance.json, format in
 * operations/README.md there) through the admission every Kotlin host uses. The panel runs the same cases, so both
 * sides accept a formula in the same places.
 */
val RecursiveVarConformanceTest by testSuite {
    val fixture = repositoryFixture("skir-src/editor/v1/fixtures").resolve("recursive_var_conformance.json")
    val document = Json.parseToJsonElement(fixture.readText()).jsonObject
    val cases = document.getValue("cases").jsonArray.map { it.jsonObject }
    val declared =
        DefaultCheckedCatalog(
            CatalogGeneration(value = "recursive var"),
            document.getValue("typeDefinitions").jsonArray.map { TypeDefinition.serializer.fromJsonCode(it.toString()).requireValid() },
        ).ready(TypeUse.serializer.fromJsonCode(document.getValue("type").toString()).requireValid())

    test("the fixture has the keys its format names, and case ids are unique") {
        document.keys shouldBe setOf("type", "typeDefinitions", "cases")
        cases.groupBy { it.getValue("id") }.filterValues { it.size > 1 }.keys shouldBe emptySet()
    }

    cases.forEach { case ->
        val id = case.getValue("id").jsonPrimitive.content
        test("$id is judged as the panel judges it") {
            case.requireKeys(setOf("id", "value", "problems"), "case $id")
            val problems =
                when (val result = declared.complete(case.getValue("value").jsonObject.compactValue())) {
                    is CompletenessResult.Invalid -> result.problems.map { it.location }
                    is CompletenessResult.Complete, is CompletenessResult.Unfinished -> emptyList()
                }
            problems.map { ValueLocation(resource = ResourceId(value = "holder"), path = it.path).compact() } shouldBe
                case.getValue("problems").jsonArray.map { it.jsonPrimitive.content }
        }
    }
}

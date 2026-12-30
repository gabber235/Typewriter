package com.typewritermc.formula.books

import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.formula.chain.USE_VALUES
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.BookUseDefinition
import com.typewritermc.library.InletDefinition
import com.typewritermc.library.ReusableDefinition
import com.typewritermc.types.catalog.DefaultCheckedCatalog
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.qualified
import com.typewritermc.types.record
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import skirout.editor.v1.compiled_content.CompilationContext
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.CompiledEdgeOrigin
import skirout.editor.v1.compiled_content.CompiledResourceKey
import skirout.editor.v1.compiled_content.InstancePath
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.LinkValue
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

private val ENTRY = TypeDefinitionId.qualified("copies", "Entry")

private fun id(name: String) = ResourceId(value = name)

private fun link(
    to: String,
    inlet: String? = null,
): DataValue =
    DataValue.LinkWrapper(
        LinkValue(
            endpoint = EndpointId(value = "copies#first"),
            target = LinkTarget(resource = id(to), opposite = null, inlet = inlet?.let(::id)),
        ),
    )

private fun resource(
    type: TypeDefinitionId,
    vararg fields: Pair<String, DataValue>,
) = AuthoringRecord.of(TypeSelection.of(type), fields.toMap())

private val reusable = "reuse" to DataValue.named(ReusableDefinition.id.namedUse(), DataValue.record())

private fun use(
    of: String,
    vararg values: Pair<String, DataValue>,
) = resource(BookUseDefinition.id, "book" to link(of), USE_VALUES to DataValue.record(*values))

private fun inlet(
    leadsTo: DataValue,
    vararg replaced: Pair<String, String>,
): AuthoringRecord {
    val items =
        replaced.map { (was, now) ->
            ListItem(
                id = ItemId(value = was),
                value = LostInput(was, was, ScalarKind.TEXT.use, now).stored(),
            )
        }
    return resource(InletDefinition.id, "leadsTo" to leadsTo, "replaced" to DataValue.listValue(items))
}

private fun at(
    source: String,
    vararg path: String,
) = CompiledResourceKey(source = id(source), context = CompilationContext(instancePath = InstancePath(segments = path.asList())))

private val triggers =
    ValuePath.root
        .field("triggers")
        .item(ItemId(value = "one"))
        .field("to")

private fun edge(
    from: String,
    to: String,
    inlet: String? = null,
    at: ValuePath = triggers,
) = CompiledEdge(
    source = at(from),
    target = at(to),
    origin =
        CompiledEdgeOrigin.createRelation(
            relation = RelationId(value = "triggers"),
            firstLocation = at,
            secondLocation = null,
            inlet = inlet?.let(::id),
        ),
)

/** A library with a city, with a gate of its own and two castles, which each have a gate inside. */
private val city: Map<ResourceId, AuthoringRecord> =
    mapOf(
        "library" to resource(ENTRY),
        "city" to resource(BookDefinition.id),
        "button" to resource(ENTRY),
        "guard" to resource(ENTRY),
        "north" to use("gate", "place" to DataValue.StringValueWrapper("north side")),
        "east_castle" to use("castle"),
        "west_castle" to use("castle"),
        "castle" to resource(BookDefinition.id, reusable),
        "corner" to resource(ENTRY),
        "front" to use("gate", "place" to DataValue.NULL),
        "castle_open" to inlet(link("front", inlet = "open_it"), "caller" to "visitor"),
        "gate" to resource(BookDefinition.id, reusable),
        "place" to resource(ENTRY),
        "lever" to resource(ENTRY),
        "open_gate" to resource(ENTRY),
        "opened" to resource(ENTRY),
        "open_it" to inlet(link("open_gate"), "visitor" to "player"),
    ).mapKeys { (name, _) -> id(name) }

private val owners =
    mapOf(
        "library" to listOf("city", "castle", "gate", "village"),
        "city" to listOf("button", "guard", "north", "east_castle", "west_castle"),
        "castle" to listOf("corner", "front", "castle_open"),
        "gate" to listOf("place", "lever", "open_gate", "opened", "open_it"),
    ).flatMap { (book, inside) -> inside.map { id(it) to id(book) } }.toMap()

/** Which copies the uses of reusable books make, and where the links of each lead. */
val BookCopiesTest by testSuite {
    val catalog = DefaultCheckedCatalog(CatalogGeneration(value = "copies"), emptyList())
    val copies = BookCopies(city, owners, catalog)

    test("each use has a copy of its own, also inside another, and a reusable book never runs by itself") {
        copies.keys.filter { it.source == id("open_gate") } shouldContainExactlyInAnyOrder
            listOf(at("open_gate", "north"), at("open_gate", "east_castle", "front"), at("open_gate", "west_castle", "front"))
        copies.keys.filter { it.source == id("button") } shouldBe listOf(at("button"))
    }

    test("a name means what is in the same copy or in the nearest one around it") {
        copies.pathOf(id("place"), listOf("east_castle", "front")) shouldBe listOf("east_castle", "front")
        copies.pathOf(id("corner"), listOf("east_castle", "front")) shouldBe listOf("east_castle")
        copies.pathOf(id("guard"), listOf("east_castle", "front")) shouldBe emptyList()
    }

    test("a use fills in a value for its own copy, and one it leaves empty is up to the book") {
        copies.givenBy(id("place"), listOf("north")) shouldBe
            ValueLocation(resource = id("north"), path = ValuePath.root.field(USE_VALUES).field("place"))
        copies.givenBy(id("place"), listOf("east_castle", "front")) shouldBe null
        copies.givenBy(id("lever"), listOf("north")) shouldBe null
    }

    test("a link inside a book stays inside each copy") {
        copies.copiesOf(edge("lever", "open_gate")).map { it.holder to it.to } shouldContainExactlyInAnyOrder
            listOf(listOf("north"), listOf("east_castle", "front"), listOf("west_castle", "front"))
                .map { it.toTypedArray() }
                .map { at("lever", *it) to at("open_gate", *it) }
    }

    test("a link through inlets leads to what is behind the last, and fills in the inputs that took over") {
        val link = copies.copiesOf(edge("button", "east_castle", inlet = "castle_open")).single()
        link.holder shouldBe at("button")
        link.to shouldBe at("open_gate", "east_castle", "front")
        link.input("caller") shouldBe "player"
        link.input("price") shouldBe "price"
    }

    test("what a use hangs behind an outlet leaves from its copy of the outlet, back to where the use stands") {
        val one = ValuePath.root.field(USE_VALUES).field("opened")
        val ofMany = one.item(ItemId(value = "one")).field("to")
        for (behind in listOf(one, ofMany)) {
            val link = copies.copiesOf(edge("north", "guard", at = behind)).single()
            link.holder shouldBe at("opened", "north")
            link.at shouldBe behind
            link.to shouldBe at("guard")
        }
    }

    test("a book names the uses in itself and in the books it imports, but never one inside a reusable book") {
        val imports = mapOf(id("village") to listOf(id("city"), id("castle"), id("gate")))
        val village = BookCopies(city + (id("village") to resource(BookDefinition.id)), owners, catalog, imports)

        village.usesNamedFrom(id("guard"), id("gate")) shouldBe listOf(id("north"))
        village.usesNamedFrom(id("village"), id("gate")) shouldBe listOf(id("north"))
        village.usesNamedFrom(id("village"), id("castle")) shouldBe listOf(id("east_castle"), id("west_castle"))
        village.usesNamedFrom(id("corner"), id("gate")) shouldBe listOf(id("front"))
    }

    test("an entry in a book follows its own copy of a variable, and one outside follows each use it can name") {
        val own = listOf("east_castle", "front")
        copies.follows(id("lever"), own, id("opened"), own) shouldBe true
        copies.follows(id("lever"), own, id("opened"), listOf("north")) shouldBe false
        copies.follows(id("guard"), emptyList(), id("opened"), listOf("north")) shouldBe true
        copies.follows(id("guard"), emptyList(), id("opened"), own) shouldBe false
        copies.follows(id("corner"), listOf("east_castle"), id("opened"), own) shouldBe true
        copies.follows(id("corner"), listOf("west_castle"), id("opened"), own) shouldBe false
        copies.follows(id("lever"), own, id("guard"), emptyList()) shouldBe true
    }

    test("the use that took the place of what a book was made from keeps what was saved before") {
        val setting = DataValue.record("first" to DataValue.StringValueWrapper("north"))
        val gate = resource(BookDefinition.id, "reuse" to DataValue.named(ReusableDefinition.id.namedUse(), setting))
        val made = BookCopies(city + (id("gate") to gate), owners, catalog)

        made.savedPath(listOf("north")) shouldBe emptyList()
        made.copySavedAs(id("opened"), emptyList()) shouldBe listOf("north")
        made.savedPath(listOf("east_castle", "front")) shouldBe listOf("east_castle", "front")
        made.copySavedAs(id("opened"), listOf("north")) shouldBe null
        copies.copySavedAs(id("opened"), emptyList()) shouldBe null
    }

    test("inlets that lead to each other lead nowhere, instead of on without end") {
        fun inletOf(
            book: String,
            leadsTo: DataValue,
        ) = resource(InletDefinition.id, "book" to link(book), "leadsTo" to leadsTo)
        val circle =
            city +
                mapOf(
                    id("open_it") to inletOf("gate", link("east_castle", inlet = "castle_open")),
                    id("castle_open") to inletOf("castle", link("north", inlet = "open_it")),
                )
        val target = LinkTarget(resource = id("north"), opposite = null, inlet = id("open_it"))

        catalog.endOf(target, circle::get) shouldBe LinkEnd.Broken("inlet_circle")
    }

    test("a book that is used inside itself is refused instead of copied without end") {
        val circle = city + (id("corner") to use("castle"))
        shouldThrow<IllegalStateException> { BookCopies(circle, owners, catalog) }
    }
}

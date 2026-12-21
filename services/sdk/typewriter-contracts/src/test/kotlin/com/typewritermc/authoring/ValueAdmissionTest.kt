package com.typewritermc.authoring

import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.ContentTypes
import com.typewritermc.types.catalog.DefaultCheckedCatalog
import com.typewritermc.types.catalog.DerivedFailure
import com.typewritermc.types.catalog.DerivedTarget
import com.typewritermc.types.catalog.content
import com.typewritermc.types.catalog.contentField
import com.typewritermc.types.integer
import com.typewritermc.types.integerScalar
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.nullable
import com.typewritermc.types.qualified
import com.typewritermc.types.record
import com.typewritermc.types.template
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldDefault
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.MapRow
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

val ValueAdmissionTest by testSuite {
    val int = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use
    val owner = ResourceId(value = "prizes")
    val prize = TypeDefinitionId.content(owner, "prize")
    val declarations =
        listOf(
            TypeDefinition.partial(
                id = prize,
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = prize, name = "gold"),
                                    type = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).template,
                                ),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
            ),
        )
    val catalog =
        DefaultCheckedCatalog(CatalogGeneration(value = "walk"), StandardTypes.definitions).withContent(
            object : ContentTypes {
                override fun written(owner: ResourceId): List<TypeDefinition> =
                    if (owner.value ==
                        "prizes"
                    ) {
                        declarations
                    } else {
                        emptyList()
                    }

                override fun heldType(
                    owner: ResourceId,
                    field: String,
                ): TypeUse? = if (field == "alias") prize.use() else null

                override fun derived(
                    owner: ResourceId,
                    key: String,
                ): DerivedTarget = DerivedTarget.Missing(DerivedFailure.NoBlock)
            },
        )
    val at = ValueLocation.of(ResourceId(value = "holder"))

    test("a patch omits required fields but checks supplied values") {
        val patch = TypeDefinitionId.qualified("typewriter", "Patch")
        val target = patch.namedUse(listOf(prize.use()))
        val checked = (catalog.resolve(target.use) as com.typewritermc.types.catalog.Resolution.Ready).value

        fun contribution(vararg fields: Pair<String, DataValue>) = DataValue.named(target, DataValue.record(*fields))
        val omitted = contribution()
        (checked.complete(omitted) as CompletenessResult.Complete).value.value shouldBe omitted
        (checked.complete(contribution("gold" to DataValue.UNFILLED)) is CompletenessResult.Unfinished) shouldBe true
        (checked.complete(contribution("gold" to DataValue.NULL)) is CompletenessResult.Invalid) shouldBe true
        (checked.complete(contribution("missing" to DataValue.integer(1))) is CompletenessResult.Invalid) shouldBe true
        (catalog.resolve(patch.namedUse(listOf(ScalarKind.TEXT.use)).use) is com.typewritermc.types.catalog.Resolution.Invalid) shouldBe
            true
    }

    test("nested patch fields keep their owners and never contribute a default") {
        val style = TypeDefinitionId.qualified("test", "style")
        val page = TypeDefinitionId.qualified("test", "page")
        val patch = TypeDefinitionId.qualified("typewriter", "Patch")
        val width = FieldOwner(definition = style, name = "width")

        fun definition(
            id: TypeDefinitionId,
            vararg fields: FieldDeclaration,
        ) = TypeDefinition.partial(
            id = id,
            representation = RepresentationTemplate.createRecord(fields = fields.toList(), form = RecordForm.CONCRETE),
        )
        val types =
            DefaultCheckedCatalog(
                CatalogGeneration(value = "contributions"),
                StandardTypes.definitions +
                    definition(
                        style,
                        FieldDeclaration.partial(
                            owner = FieldOwner(definition = style, name = "title"),
                            type = ScalarKind.TEXT.template.nullable(),
                        ),
                        FieldDeclaration.partial(
                            owner = width,
                            type = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).template,
                            fallback = FieldDefault.partial(owner = width, value = DataValue.integer(40)),
                        ),
                    ) +
                    definition(
                        page,
                        FieldDeclaration.partial(owner = FieldOwner(definition = page, name = "style"), type = style.template()),
                    ),
            )
        val target = patch.namedUse(listOf(page.use()))
        val nested = patch.namedUse(listOf(style.use()))
        val checked = (types.resolve(target.use) as com.typewritermc.types.catalog.Resolution.Ready).value
        checked.schema.fields
            .single()
            .declarationOwner shouldBe page
        checked.schema.fields
            .single()
            .type shouldBe nested.use

        fun contribution(title: DataValue) =
            DataValue.named(
                target,
                DataValue.record("style" to DataValue.named(nested, DataValue.record("title" to title))),
            )
        val cleared = contribution(DataValue.NULL)
        (checked.complete(cleared) as CompletenessResult.Complete).value.value shouldBe cleared
        val unfinished = checked.complete(contribution(DataValue.UNFILLED)) as CompletenessResult.Unfinished
        unfinished.locations.single().path shouldBe ValuePath.root.field("style").field("title")
    }

    test("only absence delegates and native admission receives the effective record") {
        val style = TypeDefinitionId.qualified("test", "style")
        val lines = FieldOwner(definition = style, name = "lines")
        val field =
            FieldDeclaration.partial(
                owner = lines,
                type = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).template,
                fallback = FieldDefault.partial(owner = lines, value = DataValue.integer(4)),
            )
        val definition =
            TypeDefinition.partial(
                id = style,
                representation = RepresentationTemplate.createRecord(fields = listOf(field), form = RecordForm.CONCRETE),
            )
        val types = DefaultCheckedCatalog(CatalogGeneration(value = "fallback"), StandardTypes.definitions + definition)
        val checked = (types.resolve(style.use()) as com.typewritermc.types.catalog.Resolution.Ready).value
        val path = ValuePath.root.field("lines")
        val stored = DataValue.named(style.namedUse(), DataValue.record(emptyMap()))

        fun written(value: DataValue) = (stored.writeField(path, value) as ValueReplacement.Replaced).value

        (checked.complete(stored) as CompletenessResult.Complete).value.value shouldBe written(DataValue.integer(4))
        stored.locate(path) shouldBe LocatedPortableValue.Missing(path)
        val authored = AuthoringRecord.of(TypeSelection.of(style))
        authored.fieldPositions(owner, types).single().value shouldBe DataValue.integer(4)
        authored.typedAt(owner, path, types)?.value shouldBe DataValue.integer(4)
        authored.field("lines") shouldBe null
        val zero = written(DataValue.integer(0))
        (checked.complete(zero) as CompletenessResult.Complete).value.value shouldBe zero
        (checked.complete(written(DataValue.UNFILLED)) is CompletenessResult.Unfinished) shouldBe true
        (checked.complete(written(DataValue.NULL)) is CompletenessResult.Invalid) shouldBe true
    }

    test("a sparse record overrides one child and follows the enclosing default for its sibling") {
        val style = TypeDefinitionId.qualified("test", "style")
        val page = TypeDefinitionId.qualified("test", "page")
        val slot = FieldOwner(definition = page, name = "style")
        val lines = DataValue.integer(4)
        val width = DataValue.integer(40)

        fun styleValue(vararg fields: Pair<String, DataValue>) = DataValue.named(style.namedUse(), DataValue.record(*fields))
        val fallback = styleValue("lines" to lines, "width" to width)
        val dimensions =
            listOf("lines", "width").map {
                FieldDeclaration.partial(
                    owner = FieldOwner(definition = style, name = it),
                    type = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).template,
                )
            }
        val field =
            FieldDeclaration.partial(
                owner = slot,
                type = style.template(),
                fallback = FieldDefault.partial(owner = slot, value = fallback),
            )

        fun definition(
            id: TypeDefinitionId,
            fields: List<FieldDeclaration>,
        ) = TypeDefinition.partial(
            id = id,
            representation = RepresentationTemplate.createRecord(fields = fields, form = RecordForm.CONCRETE),
        )
        val types =
            DefaultCheckedCatalog(
                CatalogGeneration(value = "nested"),
                StandardTypes.definitions + definition(style, dimensions) + definition(page, listOf(field)),
            )
        val checked = (types.resolve(page.use()) as com.typewritermc.types.catalog.Resolution.Ready).value
        val eight = DataValue.integer(8)
        val sparse = styleValue("lines" to eight)
        val authored = AuthoringRecord.of(TypeSelection.of(page), mapOf("style" to sparse))
        val path = ValuePath.root.field("style").field("width")
        authored.typedAt(owner, path, types)?.value shouldBe width
        val stored = DataValue.named(page.namedUse(), DataValue.RecordWrapper(authored.payload))
        val expected = DataValue.named(page.namedUse(), DataValue.record("style" to styleValue("lines" to eight, "width" to width)))
        (checked.complete(stored) as CompletenessResult.Complete).value.value shouldBe expected
        stored.locate(path) shouldBe LocatedPortableValue.Missing(path)
    }

    test("each list item reaches the visitor at its own item location") {
        val list = StandardTypes.list.namedUse(listOf(int))
        val value = DataValue.named(list, DataValue.listValue(listOf(ListItem(id = ItemId(value = "a"), value = DataValue.integer(1)))))
        walked(catalog, value, list.use, at).visited shouldContain Visited("scalar", at.item(ItemId(value = "a")))
    }

    test("a map key and its value reach the visitor at the row's key and value locations") {
        val map = StandardTypes.map.namedUse(listOf(ScalarKind.TEXT.use, int))
        val row = MapRow(id = ItemId(value = "r"), key = DataValue.StringValueWrapper("k"), value = DataValue.integer(2))
        val value = DataValue.named(map, DataValue.createMapValue(rows = listOf(row)))
        walked(catalog, value, map.use, at).visited shouldContainAll
            listOf(Visited("scalar", at.item(ItemId(value = "r")).mapKey()), Visited("scalar", at.item(ItemId(value = "r")).mapValue()))
    }

    test("a named value reaches the visitor at its own location with its expanded actual type") {
        val alias = TypeDefinitionId.contentField(owner, "alias")
        val value = DataValue.named(alias.namedUse(), DataValue.record("gold" to DataValue.integer(5)))
        walked(catalog, value, alias.use(), at).visited shouldContain Visited("record", at, prize.use())
    }

    test("two missing content types in one stored type use are two misfits at that location") {
        val first = TypeDefinitionId.content(ResourceId(value = "gone"), "first")
        val second = TypeDefinitionId.content(ResourceId(value = "gone"), "second")
        val held = StandardTypes.map.use(listOf(first.use(), second.use()))
        val reported = walked(catalog, DataValue.TypeUseWrapper(held), ScalarKind.TYPE.use, at).reported
        reported.map { it.at to (it.cause as? MisfitCause.TypeUnavailable)?.type } shouldBe listOf(at to first, at to second)
    }
}

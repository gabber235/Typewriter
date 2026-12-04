package com.typewritermc.realm.testing

import com.typewritermc.authoring.DraftBinding
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.ReachabilityQuery
import com.typewritermc.authoring.ResourceDraft
import com.typewritermc.authoring.ResourceDrafts
import com.typewritermc.authoring.field
import com.typewritermc.authoring.fieldMap
import com.typewritermc.authoring.of
import com.typewritermc.authoring.reverse
import com.typewritermc.authoring.root
import com.typewritermc.authoring.with
import com.typewritermc.checking.DraftType
import com.typewritermc.engine.pages.StaticPage
import com.typewritermc.engine.pages.StaticPageDefinition
import com.typewritermc.formula.ContentReferences
import com.typewritermc.library.PageElements
import com.typewritermc.realm.authoring.CapturedAuthoringReads
import com.typewritermc.realm.authoring.DerivedTypeOf
import com.typewritermc.realm.authoring.RealmGraphReads
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.realm.edit.WorkingViewEditContext
import com.typewritermc.realm.formula.FitOf
import com.typewritermc.testing.routes.FixtureBoard
import com.typewritermc.testing.routes.FixtureBoardAlias
import com.typewritermc.testing.routes.FixtureBoardAliasDefinition
import com.typewritermc.testing.routes.FixtureBoardBindRuns
import com.typewritermc.testing.routes.FixtureBoardDefinition
import com.typewritermc.testing.routes.FixtureBoardPin
import com.typewritermc.testing.routes.FixtureBoardPinDefinition
import com.typewritermc.testing.routes.FixtureColumn
import com.typewritermc.testing.routes.FixtureColumnDefinition
import com.typewritermc.testing.routes.FixtureEcho
import com.typewritermc.testing.routes.FixtureEchoDefinition
import com.typewritermc.testing.routes.FixtureSeeker
import com.typewritermc.testing.routes.FixtureSeekerDefinition
import com.typewritermc.types.Ref
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.integer
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.toResourceId
import com.typewritermc.types.use
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.type_catalog.ChosenArgument
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.util.UUID

/** A column of a fixture board: a number column when [number] is true, a text column otherwise. */
fun column(
    name: String,
    number: Boolean = false,
) = FixtureColumn(name, number)

/**
 * Creates a board named [name] with [columns] on the realm's static page and commits it. A creator chose nothing; [rows]
 * gives the board's rows from its row type.
 */
suspend fun RealmFixture.commitBoard(
    name: String,
    vararg columns: FixtureColumn,
    rows: (TypeUse) -> List<DataValue> = { emptyList() },
): Creation =
    commitBound(FixtureBoardDefinition.id, rows = rows) { page -> FixtureBoard<Nothing>(page, GraphPlacement(), name, columns.toList()) }

/** Creates a pin named [name] on the realm's static page whose star link names [board], and commits it. */
suspend fun RealmFixture.commitPin(
    name: String,
    board: ResourceId,
): Creation {
    val (id, reply) =
        commitElement {
            val page = resources.typesOf(StaticPageDefinition.id).single()
            encoder.record(
                TypeSelection(definition = FixtureBoardPinDefinition.id, arguments = emptyList()),
                FixtureBoardPin(Ref(page.toResourceId()), GraphPlacement(), name, Ref(board.toResourceId())),
            )
        }
    return Creation(id, reply)
}

/**
 * Creates an alias named [name] on the realm's static page whose link names [board], so its bind answers that board's row
 * type, and commits it; [rows] gives its rows from its own row type.
 */
suspend fun RealmFixture.commitAlias(
    name: String,
    board: ResourceId,
    rows: (TypeUse) -> List<DataValue> = { emptyList() },
): Creation =
    commitBound(FixtureBoardAliasDefinition.id, rows = rows) { page ->
        FixtureBoardAlias<Nothing>(page, GraphPlacement(), name, Ref(board.toResourceId()))
    }

/** Points the alias [alias] at [board] instead, so its bind answers that board's row type. */
fun RealmFixture.pointAlias(
    alias: ResourceId,
    board: ResourceId,
): EditIntent {
    val page = resources.typesOf(StaticPageDefinition.id).single()
    val pointed =
        encoder.record(
            TypeSelection(definition = FixtureBoardAliasDefinition.id, arguments = emptyList()),
            FixtureBoardAlias<Nothing>(Ref(page.toResourceId()), GraphPlacement(), "alias", Ref(board.toResourceId())),
        )
    return EditIntent.createSetValue(
        at = ValueLocation.of(alias, ValuePath.root.field("board")),
        value = checkNotNull(pointed.fieldMap["board"]),
    )
}

/**
 * Creates two echoes on the realm's static page in one commit, each naming the other, and returns their ids. The first is
 * created with its link open and points at the second once that exists.
 */
internal suspend fun RealmFixture.commitEchoes(): Pair<ResourceId, ResourceId> {
    val first = ResourceId(value = "entry-${UUID.randomUUID()}")
    val second = ResourceId(value = "entry-${UUID.randomUUID()}")
    val page = Ref<PageElements.Element, StaticPage>(resources.typesOf(StaticPageDefinition.id).single().toResourceId())

    fun echo(
        id: ResourceId,
        target: ResourceId,
    ) = encoder.record(
        TypeSelection(definition = FixtureEchoDefinition.id, arguments = emptyList()),
        FixtureEcho<Nothing>(page, GraphPlacement(), id.value, Ref(target.toResourceId())),
    )
    val towardSecond = echo(first, second)
    val createFirst = elementWrites(first) { towardSecond.with("echo", DataValue.UNFILLED) }.second
    val createSecond = elementWrites(second) { echo(second, first) }.second
    commit {
        createFirst()
        createSecond()
        checkedSet(ValueLocation.of(first, ValuePath.root.field("echo")), checkNotNull(towardSecond.fieldMap["echo"]))
    }.shouldBeCommitted()
    return first to second
}

/** A board named [name] with [columns] on the realm's static page, before it is saved. */
fun RealmFixture.board(
    name: String,
    vararg columns: FixtureColumn,
): FixtureBoard<Nothing> {
    val page = resources.typesOf(StaticPageDefinition.id).single()
    return FixtureBoard(Ref(page.toResourceId()), GraphPlacement(), name, columns.toList())
}

/**
 * Commits a board named [name] with [columns] as a client would send it that also chooses its computed row type as
 * [choice], which no creator may: the board encodes as what it is, and the choice joins its stored selection.
 */
suspend fun RealmFixture.commitBoardChoosing(
    name: String,
    choice: ChosenArgument,
    vararg columns: FixtureColumn,
): Creation {
    val (id, reply) =
        commitElement {
            encoder
                .record(TypeSelection(definition = FixtureBoardDefinition.id, arguments = emptyList()), board(name, *columns))
                .copy(configuration = TypeSelection(definition = FixtureBoardDefinition.id, arguments = listOf(choice)))
        }
    return Creation(id, reply)
}

/**
 * Creates the entry [element] makes on the realm's static page, of a type with a computed `V` and a `rows: List<V>`
 * field, and commits it with only the [chosen] arguments. The entry encodes while `V` is still open, so its rows wait for
 * that type; [rows] then gives them from the row type it computes.
 */
suspend fun RealmFixture.commitBound(
    definition: TypeDefinitionId,
    chosen: List<ChosenArgument> = emptyList(),
    rows: (TypeUse) -> List<DataValue> = { emptyList() },
    element: (Ref<PageElements.Element, StaticPage>) -> Any,
): Creation {
    val (id, reply) =
        commitElement { id ->
            val page = resources.typesOf(StaticPageDefinition.id).single()
            val items = rows(rowsOf(id)).mapIndexed { index, value -> ListItem(id = ItemId(value = "row-$index"), value = value) }
            encoder
                .record(TypeSelection(definition = definition, arguments = chosen), element(Ref(page.toResourceId())))
                .with("rows", DataValue.named(StandardTypes.list.namedUse(listOf(rowsOf(id))), DataValue.listValue(items)))
        }
    return Creation(id, reply)
}

/** A board, the row type it computes, and a definition whose value is one row of that type. */
data class ScoredRow(
    val board: ResourceId,
    val row: TypeUse,
    val holder: ResourceId,
)

/**
 * Commits a board named [name] with one number column "gold", then a definition "best" whose value is a row of the board's
 * row type with [gold] in that column.
 */
suspend fun RealmFixture.commitScoredRow(
    gold: Long = 1,
    name: String = "scores",
): ScoredRow {
    val board = commitBoard(name, column("gold", number = true)).created()
    val row = rowsOf(board)
    val holder = commitDefinition("best", plainType(row)) { plainVar(row, recordValue(row, "gold" to DataValue.integer(gold))) }.created()
    return ScoredRow(board, row, holder)
}

/** Replaces the columns of [board] with [columns]. */
fun RealmFixture.setColumns(
    board: ResourceId,
    vararg columns: FixtureColumn,
): EditIntent =
    EditIntent.createSetValue(
        at = ValueLocation.of(board, ValuePath.root.field("columns")),
        value = encoder.encode(StandardTypes.list.namedUse(listOf(FixtureColumnDefinition.id.use())).use, columns.toList()),
    )

/** The row type [owner]'s bind computes: its derived `V`. */
fun rowsOf(owner: ResourceId): TypeUse = TypeDefinitionId.derived(owner, "V").use()

/** The fields of [board]'s row type with their types, in the saved view's catalog. */
fun RealmFixture.rowFields(board: ResourceId): List<Pair<String, TypeUse>> =
    resolvedSchema(rowsOf(board)).schema.fields.map { it.key to it.type }

/** What [board] wrote down for its types: the declarations it holds and the arguments its selection chose. */
fun RealmFixture.writtenFor(board: ResourceId): List<Any> = record(board).let { it.types + it.configuration.arguments }

/** How often the graph ran the bind of [owner]'s row type `V` so far. */
internal fun RealmFixture.bindRuns(owner: ResourceId): Long = graphRuns.runsOf(DerivedTypeOf(owner, "V"))

/** How often the bind of the board named [name] ran so far, in the graph or anywhere else. */
fun boardBindRuns(name: String): Int = FixtureBoardBindRuns.of(name)

/** Creates a seeker named [name] on the realm's static page, whose bind selects the holders of its own row type, and commits it. */
suspend fun RealmFixture.commitSeeker(name: String): Creation =
    commitBound(FixtureSeekerDefinition.id) { page -> FixtureSeeker<Nothing>(page, GraphPlacement(), name) }

/** Reads what [holder]'s value means as a reader outside the graph does: an edit's guard, a search, a plan. */
internal fun RealmFixture.readTypeOutside(holder: ResourceId) {
    views.capture().use { lease -> CapturedAuthoringReads(lease.root).resourceBinding(holder) }
}

/**
 * An operation that reads what [holder]'s value means, stages a rename of [unrelated] to [name], and reads what [holder]'s
 * value means again on the staged state, without committing.
 */
internal suspend fun RealmFixture.readTypeAroundStagedRename(
    holder: ResourceId,
    unrelated: ResourceId,
    name: String,
) {
    views.capture().use { lease ->
        WorkingViewEditContext(lease.root, "read-type-staged").run {
            capturedReads.resourceBinding(holder)
            checkedSet(ValueLocation.of(unrelated, ValuePath.root.field("name")), DataValue.StringValueWrapper(name))
            capturedReads.resourceBinding(holder)
        }
    }
}

/** Whether a check that traverses to [holder] finds it of the type [expected], read through the graph as a check pass reads it. */
internal fun RealmFixture.holderFits(
    holder: ResourceId,
    expected: NamedTypeUse,
): Boolean = pinListed { it.reads.read(HolderFits(holder, expected)) }

/** A check that traverses to [holder] alone and keeps it when it is of the type [expected]. */
internal data class HolderFits(
    val holder: ResourceId,
    val expected: NamedTypeUse,
) : RealmQuery<Boolean> {
    context(reads: RealmReads)
    override fun compute(): Boolean =
        with(tracked()) {
            val ofType =
                object : DraftType<ResourceDraft> {
                    override val match = ResourceMatch.TypeWrapper(expected)

                    override fun bind(binding: DraftBinding): ResourceDraft = ResourceDrafts.bind(binding)
                }
            RealmGraphReads
                .reachable(ReachabilityQuery(setOf(holder.toResourceId()), ContentReferences.id.reverse(), ofType, maxDepth = 0))
                .resources
                .isNotEmpty()
        }
}

/** How often [resource]'s fit was judged so far. */
internal fun RealmFixture.fitRuns(resource: ResourceId): Long = graphRuns.runsOf(FitOf(resource))

/**
 * An edit an operation prepared after reading what [holder]'s value means, not yet committed: it renames [holder] to
 * [name]. What the operation read stands as its expectations. When [readElsewhereFirst], another reader of the same
 * view read it first, so the operation takes what that reader already computed.
 */
internal suspend fun RealmFixture.renameAfterReadingTypeOf(
    holder: ResourceId,
    name: String,
    readElsewhereFirst: Boolean = false,
): PreparedEdit =
    views.capture().use { lease ->
        WorkingViewEditContext(lease.root, "read-type").run {
            if (readElsewhereFirst) CapturedAuthoringReads(capturedReads.view).resourceBinding(holder)
            capturedReads.resourceBinding(holder)
            checkedSet(ValueLocation.of(holder, ValuePath.root.field("name")), DataValue.StringValueWrapper(name))
            finish()
        }
    }

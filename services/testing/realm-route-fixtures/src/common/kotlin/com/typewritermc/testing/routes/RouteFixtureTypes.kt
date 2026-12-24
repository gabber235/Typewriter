package com.typewritermc.testing.routes

import com.typewritermc.authoring.DraftBinding
import com.typewritermc.authoring.GraphLayout
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.HierarchyPath
import com.typewritermc.authoring.TimelineEntryPlacement
import com.typewritermc.authoring.orNull
import com.typewritermc.capability.RealmCapabilities
import com.typewritermc.capability.RealmCapability
import com.typewritermc.capability.RealmCapabilityPermissionDeniedException
import com.typewritermc.capability.RealmCommandContext
import com.typewritermc.capability.RealmCommandOutcome
import com.typewritermc.capability.RealmComputationContext
import com.typewritermc.checking.DraftType
import com.typewritermc.checking.TypedSelection
import com.typewritermc.configuration.default
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.Entry
import com.typewritermc.engine.pages.StaticEntry
import com.typewritermc.engine.pages.StaticPage
import com.typewritermc.formula.ContentReferences
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.formula.Var
import com.typewritermc.library.Book
import com.typewritermc.library.BookPages
import com.typewritermc.library.Page
import com.typewritermc.library.PageElements
import com.typewritermc.time.Recurrence
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.TypewriterTypeImports
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.integerScalar
import com.typewritermc.types.namedUse
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.capability.NotificationSeverity
import skirout.editor.v1.capability.PanelInstruction
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import kotlin.time.Duration
import kotlin.time.Instant

/*
 * Pages and entries for Realm route tests that the core catalog lacks, because core declares no concrete page. They
 * are declared like any extension's types, so the catalog holds exactly the contracts these declarations make.
 */

/** A page that lays out its graph entries as a graph. */
@TypewriterType(id = "2c3d4f709f214da1a406249567f016af")
data class FixtureGraphPage(
    override val book: Ref<BookPages.Page, Book>,
    override val name: String = "",
    override val chapter: HierarchyPath = HierarchyPath.Root,
    override val priority: Int = 0,
    override val elements: List<Ref<PageElements.Page, FixtureGraphEntry>> = emptyList(),
) : Page,
    GraphLayout

/** A page without a graph layout that accepts every entry, so placements of other layouts can live in it. */
@TypewriterType(id = "f77db3810ac945298e24af541eda0c5e")
data class FixtureTimelinePage(
    override val book: Ref<BookPages.Page, Book>,
    override val name: String = "",
    override val chapter: HierarchyPath = HierarchyPath.Root,
    override val priority: Int = 0,
    override val elements: List<Ref<PageElements.Page, Entry>> = emptyList(),
) : Page

/** An entry placed on a graph; it can live in either fixture page. */
@TypewriterType(id = "675473ca14714c8eada6b69ca72837c5")
data class FixtureGraphEntry(
    override val page: Ref<PageElements.Element, Page>,
    override val name: String = "",
    override val placement: GraphPlacement,
) : Entry

/** An entry placed on a timeline track; only the timeline page accepts it. */
@TypewriterType(id = "de1e9a978c1447e180e89fba2f1d946f")
data class FixtureTimelineEntry(
    override val page: Ref<PageElements.Element, FixtureTimelinePage>,
    override val name: String = "",
    override val placement: TimelineEntryPlacement,
) : Entry

/** A real entry of the core static page, so content can sit next to it on the same page. */
@TypewriterType(id = "d3f0562dba934f4290da338f21302315")
data class FixtureStaticEntry(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
) : StaticEntry

/** What a formula of a [FixtureContextEntry] reads from where it runs: a number only the engine can give. */
interface FixtureChainContext {
    val chain: Int
}

/** An entry of the core static page whose value may be computed from a context the realm cannot fill. */
@TypewriterType(id = "8e41c2d07a5b4f39b1c6e2a49d0f7b35")
data class FixtureContextEntry(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val chained: Var<Int, FixtureChainContext> = Var.Value(0),
) : StaticEntry

/**
 * A code record holding Vars, references and a list of Vars, as an extension's record would. A content reference
 * in a resource needs a collection on its path, so the references are a list. Its display name differs from its class
 * name, which is the name formulas write.
 */
@TypewriterType(id = "4061a95fbcca42ab8e7dd4824049faaf")
@TypewriterDisplay(name = "Loot")
data class FixtureLoot(
    val gold: Var<Int, DefinitionScope> = Var.Value(0),
    val bonus: Var<Int, DefinitionScope> = Var.Value(0),
    val givers: List<Ref<ContentReferences.Source, FixtureStockEntry>> = emptyList(),
    val extras: List<Var<Int, DefinitionScope>> = emptyList(),
)

object FixtureLootRules : Authoring {
    val rules =
        FixtureLootDefinition.rules {
            gold { default(0) }
            bonus { default(0) }
            givers { default(emptyList()) }
            extras { default(emptyList()) }
        }
}

/** A code union whose other case holds a Var. */
@TypewriterType(id = "c25dd9f1c4a3403cb94b110e85d77abd")
sealed interface FixtureSignal {
    data object Quiet : FixtureSignal

    data class Tuned(
        val level: Var<Int, DefinitionScope>,
    ) : FixtureSignal
}

/** A code generic, which may hold a content type. */
@TypewriterType(id = "dc79aeb4b5f8449d8fe2df2f04a53983")
data class FixtureBox<T>(
    val x: T,
)

/** An open type, which another extension may give more subtypes. */
interface FixturePrize

/** Gives the open [FixturePrize] its catalog type. */
@TypewriterTypeImports(FixturePrize::class)
internal object FixtureTypeImports

/** The open type's one subtype in this extension. */
@TypewriterType(id = "3720f680942d42d2a304e54d11f7f539")
data class FixtureCoinPrize(
    val coins: Int,
) : FixturePrize

/** Comes back whenever [every] has gone by since 1970. The schedules a creator uses are Basic's. */
@TypewriterType(id = "fb14d70a3ae14fe4843c28857c448c4f")
data class FixtureRounds(
    val every: Duration,
) : Recurrence {
    override fun next(moment: Instant): Instant = latest(moment - every, moment) + every

    override fun latest(
        moment: Instant,
        now: Instant,
    ): Instant =
        maxOf(
            moment,
            Instant.fromEpochMilliseconds(now.toEpochMilliseconds() / every.inWholeMilliseconds * every.inWholeMilliseconds),
        )
}

/** An entry of the core static page that exports its stock, so a formula naming it reads that field. */
@TypewriterType(id = "bc6081e04a5a40cf8ae9fe98216c33b1")
data class FixtureStockEntry(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val stock: Var<Int, DefinitionScope> = Var.Value(0),
    val loot: FixtureLoot = FixtureLoot(),
) : StaticEntry

/** A stock entry's export: its stock. */
@TypewriterDynamicProvider
object FixtureStockExports : DynamicProvider {
    override fun Dynamics.register() {
        each(FixtureStockEntryDefinition.id) { exports { value(FixtureStockEntryFields.stock) } }
    }
}

/** One column of a [FixtureBoard]: a row field named [name] that holds a number, or a text when [number] is false. */
@TypewriterType(id = "9a1d4c7e2b5f4e08a3c6d9f1b2e4a7c0")
data class FixtureColumn(
    val name: String = "",
    val number: Boolean = false,
)

/** An entry whose row type its own columns compute through a bind, so a creator never chooses it. */
@TypewriterType(id = "4b8e2f6a1c3d4e5f9a0b7c2d4e6f8a1b")
data class FixtureBoard<V>(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val columns: List<FixtureColumn> = emptyList(),
    val rows: List<V> = emptyList(),
) : StaticEntry

/** The column name that makes [FixtureBoardRows] fail, as an extension's own bug would. */
const val FAILING_COLUMN = "fail"

/**
 * A board's row type: one field per named column. A column without a name adds nothing; [FAILING_COLUMN] throws. A board
 * also exports its columns, so a formula naming it reads them through a hook on the board itself.
 */
@TypewriterDynamicProvider
object FixtureBoardRows : DynamicProvider {
    override fun Dynamics.register() {
        each(FixtureBoardDefinition.id) { exports { value(FixtureBoardFields.columns) } }
        bind(FixtureBoardBind.V) { board ->
            board.name.orNull()?.let(FixtureBoardBindRuns::ran)
            val columns = board.columns.orNull() ?: return@bind
            columns.items().orNull().orEmpty().forEach { item ->
                val column = columns.item(item).orNull() ?: return@forEach
                val name = column.name.orNull()?.takeIf { it.isNotBlank() } ?: return@forEach
                check(name != FAILING_COLUMN) { "The fixture bind fails on this column." }
                field(name, if (column.number.orNull() == true) integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use else ScalarKind.TEXT.use)
            }
        }
    }
}

/** How often the bind of each board ran, by the board's name, wherever it ran. */
object FixtureBoardBindRuns {
    private val runs = ConcurrentHashMap<String, AtomicInteger>()

    /** How often the bind of the board named [name] ran so far. */
    fun of(name: String): Int = runs[name]?.get() ?: 0

    internal fun ran(name: String) {
        runs.computeIfAbsent(name) { AtomicInteger() }.incrementAndGet()
    }
}

/** An entry whose bind selects every resource of its own computed type, so computing that type needs it. */
@TypewriterType(id = "8c1f5e3a9d2b4c6e8f0a1b3c5d7e9f20")
data class FixtureSeeker<V>(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val rows: List<V> = emptyList(),
) : StaticEntry

/** A seeker's row type: one count field, computed after selecting every resource that holds the seeker's own row type. */
@TypewriterDynamicProvider
object FixtureSeekerRows : DynamicProvider {
    override fun Dynamics.register() {
        bind(FixtureSeekerBind.V) { seeker ->
            val own = TypeDefinitionId.derived(seeker.id.toSkir(), "V").namedUse()
            val holders = select(TypedSelection(BareDraft(ResourceMatch.TypeWrapper(own)))).knownMatches
            field(
                "holders",
                integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use,
                fallback = DataValue.IntegerWrapper(holders.size.toString()),
            )
        }
    }
}

/** An entry whose bind selects every mirror, its own resource included, so computing its type needs that type. */
@TypewriterType(id = "0fe5ad25b675426f940020b90b336303")
data class FixtureMirror<V>(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val rows: List<V> = emptyList(),
) : StaticEntry

/** A mirror's row type: one count field, computed after binding every mirror, which reads each mirror's own type. */
@TypewriterDynamicProvider
object FixtureMirrorRows : DynamicProvider {
    override fun Dynamics.register() {
        bind(FixtureMirrorBind.V) {
            val mirrors = select(TypedSelection(BareDraft(ResourceMatch.DefinitionWrapper(FixtureMirrorDefinition.id)))).knownMatches
            field(
                "mirrors",
                integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use,
                fallback = DataValue.IntegerWrapper(mirrors.size.toString()),
            )
        }
    }
}

/** An entry whose `V` two providers bind, so neither decides it. */
@TypewriterType(id = "329cd2749bf347ffbed6f98fe80e0b69")
data class FixtureContested<V>(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val rows: List<V> = emptyList(),
) : StaticEntry

/** One of the two binds of [FixtureContested]'s `V`. */
@TypewriterDynamicProvider
object FixtureContestedFirst : DynamicProvider {
    override fun Dynamics.register() {
        bind(FixtureContestedBind.V) { field("first", ScalarKind.TEXT.use) }
    }
}

/** The other bind of [FixtureContested]'s `V`. */
@TypewriterDynamicProvider
object FixtureContestedSecond : DynamicProvider {
    override fun Dynamics.register() {
        bind(FixtureContestedBind.V) { field("second", ScalarKind.TEXT.use) }
    }
}

/** An entry whose `T` a creator chooses, held by no field, and whose row type `V` its bind computes. */
@TypewriterType(id = "6d2f9b4a8e1c4f37b05a3c9e7d1f2b84")
data class FixtureLedger<T, V>(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val failing: Boolean = false,
    val rows: List<V> = emptyList(),
) : StaticEntry

/** A ledger's row type: one text field, or a failure while the ledger is [FixtureLedger.failing]. */
@TypewriterDynamicProvider
object FixtureLedgerRows : DynamicProvider {
    override fun Dynamics.register() {
        bind(FixtureLedgerBind.V) { ledger ->
            check(ledger.failing.orNull() != true) { "The fixture ledger fails." }
            field("note", ScalarKind.TEXT.use)
        }
    }
}

/** An entry that pins one board, whatever row type that board computes. */
@TypewriterType(id = "13952bef6ef8408cb6b5d0edbeb7a25d")
data class FixtureBoardPin(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val board: Ref<FixtureBoardPins.Pin, FixtureBoard<*>>,
) : StaticEntry

/** Pins and the board each one names: a board of any row type, since no pin can name a computed one. */
@ReferenceContract("d7c8b4b90bcc4ab6b940309dca85257d")
interface FixtureBoardPinsContract {
    interface Pin : Many<FixtureBoardPin>

    interface Board : One<FixtureBoard<*>>
}

/** An entry whose row type is the row type of the board it names, which its bind answers instead of computing one. */
@TypewriterType(id = "caa22a24a9b3419c822eba2d3323bebc")
data class FixtureBoardAlias<V>(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val board: Ref<FixtureBoardAliases.Alias, FixtureBoard<*>>,
    val rows: List<V> = emptyList(),
) : StaticEntry

/** Aliases and the board each one takes its row type from. */
@ReferenceContract("d64f21bd3ad1405cb1a543b226b038ee")
interface FixtureBoardAliasesContract {
    interface Alias : Many<FixtureBoardAlias<*>>

    interface Board : One<FixtureBoard<*>>
}

/** An alias's row type: the row type its board computes, chosen or computed, read through the link. */
@TypewriterDynamicProvider
object FixtureBoardAliasRows : DynamicProvider {
    override fun Dynamics.register() {
        bind(FixtureBoardAliasBind.V) { alias ->
            val board = alias.board.orNull() ?: return@bind
            answer(board.typeArgument(0))
        }
    }
}

/** An entry whose row type is the row type of the echo it names, so two echoes naming each other alias in a loop. */
@TypewriterType(id = "e3a7254f17ee44deaa8b186fca726d36")
data class FixtureEcho<V>(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val echo: Ref<FixtureEchoes.Source, FixtureEcho<*>>,
    val rows: List<V> = emptyList(),
) : StaticEntry

/** Echoes and the echo each one answers the row type of. */
@ReferenceContract("e4b277f125214e12ad19ae9423f52adf")
interface FixtureEchoesContract {
    interface Source : Many<FixtureEcho<*>>

    interface Target : One<FixtureEcho<*>>
}

/** An echo's row type: the row type of the echo it names. */
@TypewriterDynamicProvider
object FixtureEchoRows : DynamicProvider {
    override fun Dynamics.register() {
        bind(FixtureEchoBind.V) { echo ->
            val target = echo.echo.orNull() ?: return@bind
            answer(target.typeArgument(0))
        }
    }
}

/**
 * An entry whose bind misuses an answer, as an extension's own bug would: it answers a text and then answers again
 * while [twice], or declares a field otherwise.
 */
@TypewriterType(id = "0e3c445518b0497ea425982ee02b20e5")
data class FixtureMisanswer<V>(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val twice: Boolean = false,
    val rows: List<V> = emptyList(),
) : StaticEntry

/** A misanswer's bind: an answer followed by a second answer or by a field. */
@TypewriterDynamicProvider
object FixtureMisanswerRows : DynamicProvider {
    override fun Dynamics.register() {
        bind(FixtureMisanswerBind.V) { entry ->
            answer(ScalarKind.TEXT.use)
            if (entry.twice.orNull() == true) answer(ScalarKind.TEXT.use) else field("note", ScalarKind.TEXT.use)
        }
    }
}

/** A draft type that reads a matched resource as its bare binding. */
private class BareDraft(
    override val match: ResourceMatch,
) : DraftType<DraftBinding> {
    override fun bind(binding: DraftBinding): DraftBinding = binding
}

/** Providers formula tests pass the route fixtures' code types to. */
@TypewriterFormulaProvider
object FixtureFormulas {
    /** The worth of a prize; a coin prize is worth its coins. */
    fun FixturePrize.worth(): Int = (this as? FixtureCoinPrize)?.coins ?: 0
}

/** The payload and result of the fixture capabilities: a text the capability echoes or reacts to. */
@TypewriterType(id = "5b0f7e2a9c3d4e1f8a6b2c4d6e8f0a12")
data class FixtureMessage(
    val value: String,
)

/**
 * A computation and a command for Realm invocation tests. Each echoes its payload, refuses [DENIED] with a permission
 * denial and fails on [BROKEN], so a test picks the outcome through the payload it sends.
 */
@RealmCapabilities
class FixtureCapabilities {
    /** Returns the payload unchanged. */
    @RealmCapability.Computation
    context(_: RealmComputationContext)
    suspend fun echo(request: FixtureMessage): FixtureMessage = request.also { it.react() }

    /** Notifies the panel with the payload. */
    @RealmCapability.Command
    context(_: RealmCommandContext)
    suspend fun announce(request: FixtureMessage): RealmCommandOutcome {
        request.react()
        return RealmCommandOutcome(listOf(PanelInstruction.createNotify(severity = NotificationSeverity.SUCCESS, message = request.value)))
    }

    companion object {
        const val DENIED = "denied"
        const val BROKEN = "broken"
    }
}

private fun FixtureMessage.react() {
    if (value == FixtureCapabilities.DENIED) throw RealmCapabilityPermissionDeniedException("Fixture capability denied")
    check(value != FixtureCapabilities.BROKEN) { "Fixture capability broke" }
}

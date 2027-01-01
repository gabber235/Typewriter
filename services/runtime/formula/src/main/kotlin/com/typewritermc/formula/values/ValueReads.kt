package com.typewritermc.formula.values

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.discovery.LiteralNames
import com.typewritermc.discovery.ReportedKey
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.books.BookCopies
import com.typewritermc.formula.chain.FormulaPlace
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.check.FormulaOutput
import com.typewritermc.formula.check.FormulaReads
import com.typewritermc.formula.execution.EngineOverrides
import com.typewritermc.formula.execution.Overridden
import com.typewritermc.formula.execution.StoredFields
import com.typewritermc.formula.execution.VariablePart
import com.typewritermc.formula.execution.defaultOf
import com.typewritermc.formula.execution.storedExport
import com.typewritermc.formula.execution.storedFields
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Engine
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.stored.Place
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.StoredCodec
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What a value query reads of its [ValueSource], built per query run so every read is recorded on the running query.
 * Each answer is a tracked read: the realm records it as a fact of its view, an engine as a read of its applied
 * publication.
 */
interface ValueReads {
    /** Whether this source can supply runtime stored answers. Authoring sources only check their declarations. */
    val hasStoredValues: Boolean get() = false

    /** Whether this source has live values, which only a running engine does. */
    val hasLiveValues: Boolean get() = false

    /** Whether this source has the values that only exist at runtime and that a formula reading [needed] asks for. */
    fun canAnswer(needed: FormulaReads): Boolean =
        (!(needed.stored || needed.reported) || hasStoredValues) && (!needed.live || hasLiveValues)

    fun <T : Live> live(key: LiveKey<T>): LiveAnswer<T> = error("Live values are read on an engine.")

    fun <T : Live> liveAll(declaration: String): List<T> = error("Live values are read on an engine.")

    /** The overrides variables are read with, or null where they read as what is saved, which `Changes` always do. */
    val overrides: EngineOverrides? get() = null

    /** Whether a name alone reads what is saved, as it does while changes are made and judged. */
    val readsSaved: Boolean get() = false

    /**
     * What overrides made of variables where the changes that run here were tried, by [takenKey]. Null is one that none
     * changed. There is no map at all where nothing was tried before.
     */
    val taken: Map<String, DataValue?>? get() = null

    /** What the servers that are on told of [part], or null when none of their overrides changes it. Only the realm asks this. */
    fun told(part: VariablePart): Overridden? = null

    /** What the formulas at [place] of [entry] can read of the entries a chain passes. */
    fun outputs(
        entry: ResourceId,
        place: FormulaPlace,
    ): List<FormulaOutput> = emptyList()

    /** The name of every output [entry] declares, wherever chains take it. */
    fun outputNames(entry: ResourceId): Set<String> = emptySet()

    /** What naming [resource] reads, as its hooks export it, or null when it exports nothing and naming it gives a reference. */
    fun exportOf(resource: ResourceId): CompiledExport?

    /** The copies of what is in reusable books, which only a publication has. */
    val copies: BookCopies? get() = null

    /** Whether [resource] exports a value for each set of its keys, which overrides can change. */
    fun hasRows(resource: ResourceId): Boolean = exportOf(resource) is CompiledExport.StoredWrapper

    /** Whether the game says what [resource] is, so that nothing is ever stored of it. */
    fun isGiven(resource: ResourceId): Boolean = storedExport(resource)?.given == true

    /** Whether changes can write what [resource] exports. */
    fun writable(resource: ResourceId): Boolean = hasRows(resource) && !isGiven(resource)

    /** Where the list of requirements on the stored value of [resource] sits, or null when it can declare none. */
    fun requirements(resource: ResourceId): ValueLocation? =
        storedExport(resource)?.requirements?.let { ValueLocation(resource = resource, path = it) }

    fun storedValue(
        place: Place,
        at: ValueLocation,
        reads: QueryReads<ValueSource>,
    ): Any? =
        storedRow(StoredCodec(catalog, bindings).wire(place))?.toFormulaValue(checkNotNull(reads.read(NamedAs(at.resource))), at, catalog)

    /** The fields that were written of the thing at [place], or null when none was. */
    fun storedFields(place: Place): StoredFields? = storedRow(StoredCodec(catalog, bindings).wire(place))?.storedFields()

    /** The rows that have the keys of [within], and maybe not those that hold something else than [holding]. */
    fun storedRows(
        within: Place,
        holding: DataValue?,
    ): Map<Place, DataValue> {
        val codec = StoredCodec(catalog, bindings)
        return storedRows(codec.wire(within).copy(holding = holding)).mapKeys { (at, _) -> codec.place(at) }
    }

    fun storedRow(query: StoredPlace): DataValue? = error("Stored values require a runtime view")

    fun storedRows(query: StoredPlace): Map<StoredPlace, DataValue> = error("Stored values require a runtime view")

    /**
     * What the last report of [engine] says of each value [about] is about, or null when it never reported or cannot tell
     * which it has.
     */
    fun facts(
        about: ReportedKey,
        engine: Engine,
        reads: QueryReads<ValueSource>,
    ): Map<Any, Any>? = reads.read(FactsOn(about, engine))

    /** The reader's catalog: the code catalog with the types the source's records declare. */
    val catalog: CheckedCatalog

    /** The native bindings over [catalog]. */
    val bindings: NativeBindingRegistry

    /** The provider functions formulas call, by source name. */
    val functions: Map<String, List<FormulaFunction>>

    /** The values formulas write out by name. */
    val literals: LiteralNames get() = LiteralNames.NONE

    /** The code types formulas name by their source name, each with its extension. */
    val typeNames: Map<String, List<CatalogType>>

    /** The extensions formulas qualify code types by. */
    val typeExtensions: Set<ExtensionName>

    /** The single immediate owner, or null for a root, missing resource or ambiguous ownership. */
    fun owner(resource: ResourceId): ResourceId?

    /** The whole record of [resource], or null when it has none. */
    fun record(resource: ResourceId): AuthoringRecord?

    /** The value stored at [at]: unavailable when it is missing or unfilled, failed when it cannot be read. */
    fun value(at: ValueLocation): Availability<DataValue>

    /** The complete type [resource]'s root is bound to, or null when it is gone or its type does not resolve. */
    fun resourceType(resource: ResourceId): CheckedType?

    /** The resources [name] means where the formula at [at] looks it up. */
    fun names(
        at: ValueLocation,
        name: String,
    ): List<ResourceId>

    /** The resources [name] means in the book that goes by [book] where the formula at [at] sits, or null when none does. */
    fun namesInBook(
        at: ValueLocation,
        book: String,
        name: String,
    ): List<ResourceId>? = null

    /** What the imported book that brings [target] in goes by where the formula at [at] sits, or null for none. */
    fun bookOf(
        at: ValueLocation,
        target: ResourceId,
    ): String? = null

    /**
     * Where the value [resource] exports sits, or null when it exports none and naming it gives a reference. A variable of
     * one value exports its default, and one with fields the whole of what it holds.
     */
    fun export(resource: ResourceId): ValueLocation? =
        when (val export = exportOf(resource)) {
            is CompiledExport.ValueWrapper -> ValueLocation(resource = resource, path = export.value)
            is CompiledExport.StoredWrapper -> defaultOf(resource) ?: ValueLocation(resource = resource, path = export.value.holds)
            else -> null
        }
}

/** What the stored report of [engine] says of each value, so its readers rerun only when that report changes. */
private data class FactsOn(
    val about: ReportedKey,
    val engine: Engine,
) : Query<ValueSource, Map<Any, Any>?> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): Map<Any, Any>? {
        val values = valuesOf(reads)
        val codec = StoredCodec(values.catalog, values.bindings)
        val stored = values.storedRow(codec.wire(about.place(engine))) ?: return null
        return about.facts(codec.record(stored) as ServerReport)
    }
}

/**
 * A graph key of one resource. Its hash mixes in the kind of key, so the many keys of one resource, which differ only in
 * kind, fall in bins of their own in the graph's maps instead of sharing one bin per resource.
 */
abstract class ResourceKey {
    abstract val resource: ResourceId

    final override fun hashCode(): Int = 31 * javaClass.name.hashCode() + resource.hashCode()
}

/** The name a creator gave [resource], or null when it is gone or has none. */
fun ValueReads.givenName(resource: ResourceId): String? {
    val stored = (value(ValueLocation.of(resource).field("name")) as? Availability.Available)?.value
    return (stored as? DataValue.StringValueWrapper)?.value?.takeIf { it.isNotBlank() }
}

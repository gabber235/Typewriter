package com.typewritermc.formula.values

import com.typewritermc.authoring.Availability
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.check.FormulaReads
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.stored.Place
import com.typewritermc.stored.StoredCodec
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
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
    fun canAnswer(needed: FormulaReads): Boolean = (!needed.stored || hasStoredValues) && (!needed.live || hasLiveValues)

    fun <T : Live> live(key: LiveKey<T>): LiveAnswer<T> = error("Live values are read on an engine.")

    fun <T : Live> liveAll(declaration: String): List<T> = error("Live values are read on an engine.")

    /** What naming [resource] reads, as its hooks export it, or null when it exports nothing and naming it gives a reference. */
    fun exportOf(resource: ResourceId): CompiledExport?

    /** Whether [resource] exports a value formulas can change. */
    fun writable(resource: ResourceId): Boolean = exportOf(resource) is CompiledExport.StoredWrapper

    /** Where the list of requirements on the stored value of [resource] sits, or null when it can declare none. */
    fun requirements(resource: ResourceId): ValueLocation? =
        (exportOf(resource) as? CompiledExport.StoredWrapper)?.value?.requirements?.let { ValueLocation(resource = resource, path = it) }

    fun storedValue(
        place: Place,
        at: ValueLocation,
        reads: com.typewritermc.formula.graph.QueryReads<ValueSource>,
    ): Any? =
        storedRow(StoredCodec(catalog, bindings).wire(place))?.toFormulaValue(checkNotNull(reads.read(NamedAs(at.resource))), at, catalog)

    fun storedRow(query: skirout.editor.v1.stored.StoredPlace): DataValue? = error("Stored values require a runtime view")

    /** The reader's catalog: the code catalog with the types the source's records declare. */
    val catalog: CheckedCatalog

    /** The native bindings over [catalog]. */
    val bindings: NativeBindingRegistry

    /** The provider functions formulas call, by source name. */
    val functions: Map<String, List<FormulaFunction>>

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

    /** Where the value [resource] exports sits, or null when it exports none and naming it gives a reference. */
    fun export(resource: ResourceId): ValueLocation? = exportOf(resource)?.path?.let { ValueLocation(resource = resource, path = it) }
}

/** The path inside its resource that naming it reads, or null for a kind of export this version does not know. */
val CompiledExport.path: ValuePath?
    get() =
        when (this) {
            is CompiledExport.ValueWrapper -> value
            is CompiledExport.StoredWrapper -> value.default
            else -> null
        }

/**
 * A graph key of one resource. Its hash mixes in the kind of key, so the many keys of one resource, which differ only in
 * kind, fall in bins of their own in the graph's maps instead of sharing one bin per resource.
 */
abstract class ResourceKey {
    abstract val resource: ResourceId

    final override fun hashCode(): Int = 31 * javaClass.name.hashCode() + resource.hashCode()
}

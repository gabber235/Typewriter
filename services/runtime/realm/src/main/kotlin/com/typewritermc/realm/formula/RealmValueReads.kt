package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.discovery.LiteralNames
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.chain.FormulaPlace
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.check.FormulaOutput
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.realm.authoring.OwnerOf
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.RealmValues
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.formulaExtensions
import com.typewritermc.realm.authoring.formulaTypeNames
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.definition
import skirout.editor.v1.checking.MissedOutput
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** What the formula layer gives the queries of a realm. */
internal object FormulaValues : RealmValues {
    override fun of(reads: RealmReads): ValueReads = RealmValueReads(reads)

    override fun missedAlong(entry: ResourceId): RealmQuery<List<MissedOutput>> = MissedAlong(entry)
}

/**
 * The realm's answers to the shared value queries, built per query run: records, values and the catalog through the
 * running query's tracked reader, so each is a fact of the view; names through the formula scopes ([NameAt]); exports
 * through what the hooks say ([DynamicOf]).
 */
internal class RealmValueReads(
    private val reads: RealmReads,
) : ValueReads {
    private val authored = with(reads) { tracked() }

    override val catalog: CheckedCatalog get() = authored.viewCatalog.checked

    override val bindings: NativeBindingRegistry get() = authored.viewCatalog.nativeBindings

    override val functions: Map<String, List<FormulaFunction>> by lazy { with(reads) { extensions.functions } }

    override val typeNames: Map<String, List<CatalogType>> by lazy { with(reads) { formulaTypeNames } }

    override val typeExtensions: Set<ExtensionName> by lazy { with(reads) { formulaExtensions } }

    override val literals: LiteralNames get() = with(reads) { extensions.literals }

    override fun owner(resource: ResourceId): ResourceId? = reads.read(OwnerOf(resource))

    override fun record(resource: ResourceId): AuthoringRecord? = authored.record(resource)

    override fun value(at: ValueLocation): Availability<DataValue> = authored.authoredValue(at)

    override fun resourceType(resource: ResourceId): CheckedType? =
        ((authored.resourceBinding(resource) as? Availability.Available)?.value?.type as? ResourceType.Complete)?.checked

    override fun names(
        at: ValueLocation,
        name: String,
    ): List<ResourceId> = reads.read(NameAt(at, name)).orEmpty()

    override fun namesInBook(
        at: ValueLocation,
        book: String,
        name: String,
    ): List<ResourceId>? = reads.read(NameAt(at, name, book))

    override fun bookOf(
        at: ValueLocation,
        target: ResourceId,
    ): String? = with(reads) { at.bookOf(target) }

    override fun outputs(
        entry: ResourceId,
        place: FormulaPlace,
    ): List<FormulaOutput> {
        // Any other type keeps chains out of what its formulas depend on.
        val type = record(entry)?.configuration?.definition ?: return emptyList()
        return if (with(reads) { isChained(type) }) reads.read(ReadableOutputs(entry, place)) else emptyList()
    }

    override fun outputNames(entry: ResourceId): Set<String> = reads.read(OutputNamesOf(entry))

    override fun exportOf(resource: ResourceId): CompiledExport? = reads.read(DynamicOf(resource)).export
}

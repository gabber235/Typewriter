package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.check.FormulaEnvironment
import com.typewritermc.formula.values.SourceFormulaEnvironment
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.formulaExtensions
import com.typewritermc.realm.authoring.formulaTypeNames
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.ResourceType
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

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

    override fun record(resource: ResourceId): AuthoringRecord? = authored.record(resource)

    override fun value(at: ValueLocation): Availability<DataValue> = authored.authoredValue(at)

    override fun resourceType(resource: ResourceId): CheckedType? =
        ((authored.resourceBinding(resource) as? Availability.Available)?.value?.type as? ResourceType.Complete)?.checked

    override fun names(
        at: ValueLocation,
        name: String,
    ): List<ResourceId> = reads.read(NameAt(at, name))

    override fun export(resource: ResourceId): ValueLocation? = reads.read(DynamicOf(resource)).exports
}

/** What the checker asks the realm about the formula at [at], every read recorded on [reads]' running query. */
internal fun realmFormulaEnvironment(
    at: ValueLocation,
    reads: RealmReads,
): FormulaEnvironment = SourceFormulaEnvironment(at, reads)

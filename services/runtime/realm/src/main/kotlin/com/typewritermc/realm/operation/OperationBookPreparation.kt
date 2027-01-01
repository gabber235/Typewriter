@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.operation

import com.typewritermc.authoring.CheckedWriteResult
import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.DefaultInitializationRuntime
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.GraphPlacementDefinition
import com.typewritermc.authoring.boundCollectionPath
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.edit.toDataValue
import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.authoring.with
import com.typewritermc.configurations.ManagedConfigurationTargets
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.ParameterDefinition
import com.typewritermc.formula.chain.DeclaredChains
import com.typewritermc.formula.chain.USE_VALUES
import com.typewritermc.formula.chain.parameters
import com.typewritermc.formula.values.formulaSites
import com.typewritermc.identity.IdDefinition
import com.typewritermc.library.Book
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.BookImport
import com.typewritermc.library.BookImportDefinition
import com.typewritermc.library.BookImports
import com.typewritermc.library.BookPages
import com.typewritermc.library.BookUse
import com.typewritermc.library.BookUses
import com.typewritermc.library.FilledPerUse
import com.typewritermc.library.Importer
import com.typewritermc.library.Imports
import com.typewritermc.library.Inlet
import com.typewritermc.library.InletDefinition
import com.typewritermc.library.Outlet
import com.typewritermc.library.OutletDefinition
import com.typewritermc.library.Page
import com.typewritermc.library.PageElements
import com.typewritermc.library.Reusable
import com.typewritermc.library.ReusableDefinition
import com.typewritermc.operations.OperationPreparation
import com.typewritermc.realm.authoring.RelationReads
import com.typewritermc.realm.authoring.graphPlacementLocation
import com.typewritermc.types.Ref
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.Type
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.catalog.referencedDefinitions
import com.typewritermc.types.encodeGeneratedDefault
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import com.typewritermc.types.with
import skirout.editor.v1.authoring.ConnectIntent
import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.catalog.PreparationTarget
import skirout.editor.v1.catalog.PreparedContent
import skirout.editor.v1.catalog.ValuePreparationRequest
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** What a selection became: its [book], the first [use] of it, and what a creator is [told] of it before they agree. */
internal class BookFromSelection(
    val book: ResourceId,
    val use: ResourceId,
    val told: String,
)

/** What a creator calls the new book and the first use of it. */
internal class BookNames(
    val title: String,
    val use: String,
)

/**
 * Moves the [selection] into a reusable book of its own, [called] what the creator chose, and puts one use of it where it
 * was. The entry for that is a [useType]. What went over the edge of the selection goes through that use from then on, and the
 * use keeps what was saved, so nothing changes for whoever plays.
 */
internal class OperationBookPreparation(
    private val operation: OperationPreparation,
    private val relations: RelationReads,
    private val moves: OperationRelationPreparation,
    private val selection: BookSelection,
    private val useType: TypeDefinitionId,
    private val called: BookNames,
) {
    private val catalog get() = relations.catalog
    private val from = selection.from
    private val book = operation.identities.resource("book").toSkir()
    private val use = operation.identities.resource("use").toSkir()

    /** The page in the new book of everything that moves. */
    private val pages = hashMapOf<ResourceId, ResourceId>()

    suspend fun turn(): BookFromSelection {
        requireFreeName()
        val stand = placeForUse()
        val given = selection.filled.associateWith { checkNotNull(record(it).field(VALUE)) }
        val leaving = selection.leaving.map { it.copy(outlet = operation.identities.resource("outlet:${it.key}").toSkir()) }
        val behind = leaving.associate { it.outlet.value to it.keptBehind() }
        val reading =
            selection.named
                .map { it.source }
                .distinct()
                .flatMap { throughUse(it) }

        create(book, encoded(BookDefinition.id.use(), newBook()))
        movePages()
        // Without anything to connect, a use could stand nowhere.
        val entered = selection.entered.keys.ifEmpty { if (leaving.isEmpty()) setOf(stand.entry) else emptySet() }
        val inlets = entered.associateWith { createInlet(it) }
        leaving.forEach { createOutlet(it) }
        setReuse(first = null)
        createUse(stand, given.mapKeys { it.key.value } + behind)
        setReuse(first = use)

        selection.entered.forEach { (target, links) -> links.forEach { lead(it, use, inlets.getValue(target)) } }
        leaving.forEach { out -> out.links.forEach { lead(it, out.outlet, null) } }
        reading.forEach { (at, formula) -> set(at, formula) }
        (selection.users + from).forEach { importInto(it) }
        return BookFromSelection(book, use, told(entered))
    }

    /** Formulas outside find what they read by the name of the use, so that has to mean only the use. */
    private fun requireFreeName() {
        require(called.use.isNotBlank()) { "Give the first use a name." }
        val staying = relations.owned(from).flatMap(relations::owned).filter { it !in selection.entries }
        require(staying.none { relations.nameOf(it) == called.use }) {
            "`${called.use}` is already the name of something in this book. Give the first use another name."
        }
    }

    private class Stand(
        val entry: ResourceId,
        val page: ResourceId,
    )

    private fun placeForUse(): Stand {
        val connected = selection.entered.keys + selection.leaving.map { selection.entryWith(it.links.first().source) }
        val entry =
            requireNotNull((connected + selection.entries).firstOrNull { relations.connectablePageOf(it) != null }) {
                "Select at least one entry of a sequence or manifest page as well, so that the first use has a place to stand."
            }
        return Stand(entry, checkNotNull(relations.connectablePageOf(entry)))
    }

    private fun newBook(): Book {
        val library = checkNotNull(relations.owners(from).singleOrNull()) { "The book is in no library." }
        val names = shortNames()
        val lines = selection.imported.keys.map { BookImport(Ref(it.toResourceId()), names[it].orEmpty()) }
        return Book(library = Ref(library.toResourceId()), title = called.title, reuse = Reusable(), imports = Imports(books = lines))
    }

    /** What the book the selection was in calls the books it imports, so that the new one calls them the same. */
    private fun shortNames(): Map<ResourceId, String> =
        relations.links.values
            .filter { it.source == from && relations.contract(it.id.endpoint).id == BookImports.id }
            .associate { line ->
                val at =
                    ValuePath(
                        segments =
                            line.id.location.path.segments
                                .dropLast(1),
                    ).field(BookImport::shortName.name)
                line.target.resource to (record(from).valueAt(at) as? DataValue.StringValueWrapper)?.value.orEmpty()
            }

    /** Gives each page with an entry that moves one of its own in the new book, of the same kind and name. */
    private suspend fun movePages() {
        val byPage = selection.entries.groupBy { checkNotNull(relations.owners(it).singleOrNull()) { "An entry has to be on one page." } }
        byPage.forEach { (page, entries) ->
            val twin = operation.identities.resource("page:${page.value}").toSkir()
            val old = record(page)
            val elements = checkNotNull(old.field(Page::elements.name))
            create(twin, old.with(Page::elements.name, elements.withItems(emptyList())).with(Page::book.name, DataValue.UNFILLED))
            link(twin, Page::book.name, BookPages.contract.second.id, book)
            with(operation) { moves.move(entries, twin) }
            entries.forEach { pages[it] = twin }
        }
    }

    private suspend fun createInlet(target: ResourceId): ResourceId {
        val id = operation.identities.resource("inlet:${target.value}").toSkir()
        val at = placementOf(target)
        val inlet =
            Inlet(
                book = Ref(book.toResourceId()),
                page = Ref(pages.getValue(target).toResourceId()),
                placement = at.copy(x = at.x - at.width - GAP),
                name = relations.nameOf(target),
                leadsTo = Ref(target.toResourceId()),
            )
        create(id, encoded(InletDefinition.id.use(), inlet))
        return id
    }

    /** An outlet that gives what the entry outside asks for, so what the links into it fill in stays as it is. */
    private suspend fun createOutlet(leaving: Leaving) {
        val entry = selection.entryWith(leaving.links.first().source)
        val at = placementOf(entry)
        val outlet =
            Outlet(
                book = Ref(book.toResourceId()),
                page = Ref(pages.getValue(entry).toResourceId()),
                placement = at.copy(x = at.x + at.width + GAP),
                name = relations.nameOf(leaving.target),
                connects = Type(leaving.type),
            )
        create(leaving.outlet, encoded(OutletDefinition.id.use(), outlet).with(Outlet::gives.name, askedBy(leaving.target)))
    }

    private fun askedBy(target: ResourceId): DataValue {
        val record = record(target)
        val asked = DeclaredChains(catalog.extensions.chains, catalog.checked).inputs(record.configuration.definition, record.fields)
        val items =
            asked.map {
                ListItem(
                    id = ItemId(value = it.key),
                    value = encode(ParameterDefinition.id.use(), Parameter(it.name, Type(it.type))),
                )
            }
        return DataValue.named(StandardTypes.list.namedUse(listOf(ParameterDefinition.id.use())), DataValue.listValue(items))
    }

    /** What the use connects behind this outlet: the first link that led there, with nothing else it said. */
    private fun Leaving.keptBehind(): DataValue {
        val held = checkNotNull(record(links.first().source).valueAt(field))
        val item = item ?: return drawnAnew(held)
        return held.withItems(held.itemsInside().filter { it.id == item }.map { it.copy(value = drawnAnew(it.value)) })
    }

    /** The [link] as a creator would draw it. What it fills in and when it is followed stay with the one inside the book. */
    private fun drawnAnew(link: DataValue): DataValue {
        val named = link as? DataValue.NamedWrapper ?: return link
        val held = named.value.payload as? DataValue.RecordWrapper ?: return link
        val drawn = preparedAs(PreparationTarget.ValueWrapper(named.value.actualType.use)) as PreparedContent.ValueWrapper
        val fields = ((drawn.value as DataValue.NamedWrapper).value.payload as DataValue.RecordWrapper).value
        val links = held.value.fields.filter { it.value.unwrapNamed() is DataValue.LinkWrapper }
        return DataValue.named(
            named.value.actualType,
            DataValue.RecordWrapper(links.fold(fields) { record, field -> record.with(field.name, field.value) }),
        )
    }

    private suspend fun createUse(
        stand: Stand,
        values: Map<String, DataValue>,
    ) {
        create(
            use,
            prepared(useType)
                .with(BookUse::placement.name, encode(GraphPlacementDefinition.id.use(), placementOf(stand.entry)))
                .with(BookUse::name.name, DataValue.StringValueWrapper(called.use))
                .with(USE_VALUES, DataValue.named(TypeDefinitionId.derived(use, "T").namedUse(), DataValue.record(values))),
        )
        link(use, BookUse::page.name, PageElements.contract.second.id, stand.page)
        link(use, BookUse::book.name, BookUses.contract.first.id, book)
    }

    private suspend fun setReuse(first: ResourceId?) {
        val reuse =
            Reusable(
                filled = selection.filled.map { FilledPerUse(Ref(it.toResourceId())) },
                shown = selection.shown.mapTo(linkedSetOf()) { Ref(it.toResourceId()) },
                first = first?.toResourceId(),
            )
        set(ValueLocation.of(book).field(Book::reuse.name), encode(ReusableDefinition.id.use(), reuse))
    }

    /** The formulas of [reader] with the name of the use before everything they read that moves, as in `north_gate.open`. */
    private fun throughUse(reader: ResourceId): List<Pair<ValueLocation, DataValue>> {
        val shown = selection.shown.mapTo(hashSetOf()) { it.toResourceId() }
        return record(reader).formulaSites(reader, catalog.checked).mapNotNull { site ->
            site.formula.readThrough(called.use, ::isMadeOnce) { it in shown }?.let { site.at to it.toDataValue(catalog, reader) }
        }
    }

    /** Whether Typewriter makes the things of this variable, so that a call of it makes a new one. */
    private fun isMadeOnce(variable: com.typewritermc.types.ResourceId): Boolean =
        record(variable.toSkir()).field(KEYS).parameters().any { it.type == IdDefinition.id.use() }

    private suspend fun importInto(importer: ResourceId) {
        val lines = ValueLocation.of(importer).field(Importer::imports.name).field(Imports::books.name)
        operation.insert(boundCollectionPath(lines), null, encode(BookImportDefinition.id.use(), BookImport(Ref(book.toResourceId()))))
    }

    /** What a creator reads before they agree. */
    private fun told(entered: Collection<ResourceId>): String {
        fun names(resources: Collection<ResourceId>) =
            resources
                .map(relations::toldNameOf)
                .distinct()
                .sorted()
                .joinToString()

        fun line(
            what: String,
            resources: Collection<ResourceId>,
        ) = if (resources.isEmpty()) null else "$what: ${names(resources)}."
        val chosen = operation.invocation.targets.mapTo(hashSetOf()) { it.toSkir() }
        return listOfNotNull(
            "${called.title} becomes a book, and ${called.use}, the first use of it, takes the place of what you selected. " +
                "What was saved stays.",
            line("Goes along, because nothing else reads it", selection.entries.filter { it !in chosen }),
            line("Filled in for each use", selection.filled),
            line(
                "Shown to other books and read as ${called.use}.${selection.shown.firstOrNull()?.let(relations::nameOf)}",
                selection.shown,
            ),
            line("Inlets", entered),
            line("Outlets", selection.leaving.map { it.target }),
            *selection.imported
                .map { (book, used) ->
                    line("Stays in ${relations.titleOf(book)}, which ${called.title} imports", used)
                }.toTypedArray(),
        ).joinToString("\n\n")
    }

    private fun record(resource: ResourceId): AuthoringRecord = relations.recordOf(resource)

    private suspend fun create(
        id: ResourceId,
        record: AuthoringRecord,
    ) = operation.create(id.toResourceId(), record)

    private suspend fun set(
        at: ValueLocation,
        value: DataValue,
    ) {
        val written = operation.checkedSet(at, value)
        check(written == CheckedWriteResult.Applied) { "What the new book needs at $at was refused: $written" }
    }

    private suspend fun link(
        source: ResourceId,
        field: String,
        endpoint: EndpointId,
        target: ResourceId,
    ) {
        val id = LinkOccurrenceId(endpoint = endpoint, location = ValueLocation.of(source).field(field))
        lead(LinkOccurrence(id = id, source = source, target = LinkTarget(resource = target, opposite = null, inlet = null)), target, null)
    }

    /** Leads the link at the place of [link] to [target] from now on, with all that the link says besides. */
    private suspend fun lead(
        link: LinkOccurrence,
        target: ResourceId,
        inlet: ResourceId?,
    ) {
        val source = link.copy(target = LinkTarget(resource = target, opposite = null, inlet = inlet))
        val counterpart = moves.counterpartFor(source, target, operation.choices)
        operation.connect(ConnectIntent(source = source, target = target, counterpart = counterpart, inlet = inlet))
    }

    private fun placementOf(entry: ResourceId): GraphPlacement {
        val at = catalog.graphPlacementLocation(entry, record(entry)) ?: return GraphPlacement()
        val type = ready(GraphPlacementDefinition.id.use())
        val placement = record(entry).valueAt(at.path)?.let(type::complete) as? CompletenessResult.Complete ?: return GraphPlacement()
        return catalog.nativeBindings.bind(type).decode(placement.value) as GraphPlacement
    }

    private fun ready(type: TypeUse) = (catalog.checked.resolve(type) as Resolution.Ready).value

    private fun encode(
        type: TypeUse,
        value: Any,
    ): DataValue = catalog.nativeBindings.bind(ready(type)).encodeGeneratedDefault(value)

    private fun encoded(
        type: TypeUse,
        value: Any,
    ): AuthoringRecord {
        val written = encode(type, value) as DataValue.NamedWrapper
        val fields = (written.value.payload as DataValue.RecordWrapper).value.fields
        return AuthoringRecord(configuration = TypeSelection.of(written.value.actualType), fields = fields, types = emptyList())
    }

    private fun prepared(type: TypeDefinitionId): AuthoringRecord =
        (preparedAs(PreparationTarget.RecordWrapper(TypeSelection.of(type))) as PreparedContent.RecordWrapper).value

    private fun preparedAs(target: PreparationTarget): PreparedContent {
        val request = ValuePreparationRequest(catalog = catalog.generation, target = target, suppliedValue = null)
        return DefaultInitializationRuntime(catalog.checked, catalog.nativeBindings).prepareNow(request).content
    }

    private companion object {
        const val VALUE = "value"
        const val KEYS = "keys"

        /** How much room there is between an entry and the inlet or outlet beside it. */
        const val GAP = 1
    }
}

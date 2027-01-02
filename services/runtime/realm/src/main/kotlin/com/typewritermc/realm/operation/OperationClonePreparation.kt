@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.operation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.boundCollectionPath
import com.typewritermc.authoring.edit.inverseAt
import com.typewritermc.authoring.edit.oppositeOf
import com.typewritermc.authoring.edit.projectionKey
import com.typewritermc.authoring.edit.sortedByKeyOnce
import com.typewritermc.authoring.field
import com.typewritermc.authoring.id
import com.typewritermc.authoring.item
import com.typewritermc.authoring.mapKey
import com.typewritermc.authoring.mapValue
import com.typewritermc.authoring.name
import com.typewritermc.authoring.of
import com.typewritermc.authoring.payload
import com.typewritermc.authoring.root
import com.typewritermc.checking.InputIdentity
import com.typewritermc.configurations.ConfigurationTargets
import com.typewritermc.configurations.ManagedConfigurationTargets
import com.typewritermc.library.BookImport
import com.typewritermc.library.BookImportDefinition
import com.typewritermc.library.BookImports
import com.typewritermc.library.Importer
import com.typewritermc.library.Imports
import com.typewritermc.operations.OperationPreparation
import com.typewritermc.realm.authoring.RelationReads
import com.typewritermc.realm.catalog.ownershipRelationIds
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.remappingContent
import com.typewritermc.types.endpoint
import com.typewritermc.types.field
import com.typewritermc.types.fields
import com.typewritermc.types.items
import com.typewritermc.types.listValue
import com.typewritermc.types.mapValue
import com.typewritermc.types.named
import com.typewritermc.types.payload
import com.typewritermc.types.record
import com.typewritermc.types.rows
import com.typewritermc.types.setValue
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unknownVariant
import skirout.editor.v1.authoring.ConnectIntent
import skirout.editor.v1.authoring.CounterpartChoice
import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.MapRow
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** Copies the ownership closure before reconnecting any of its references. */
internal class OperationClonePreparation(
    private val reads: RelationReads,
    private val relations: OperationRelationPreparation,
    private val layouts: OperationLayoutPreparation,
) {
    private val catalog get() = reads.catalog
    private val capturedReads get() = reads.reads

    private fun incoming(
        resource: ResourceId,
        relation: RelationId,
    ): List<LinkProjection> {
        if (catalog.relations.none { it.id == relation }) return emptyList()
        capturedReads.observeInput(InputIdentity.Incoming(resource, relation, TraversalDirection.REVERSE))
        return reads.linksAt(resource, relation, TraversalDirection.REVERSE).sortedByKeyOnce(::projectionKey)
    }

    /** Copies the ownership closures of [roots] under their current owners and returns the copied roots in order. */
    context(operation: OperationPreparation)
    suspend fun duplicateOwned(roots: List<ResourceId>): List<ResourceId> {
        require(roots.isNotEmpty() && roots.distinct().size == roots.size)
        val resources = reads.resources
        val owning = catalog.ownershipRelationIds
        val closure = linkedSetOf<ResourceId>()
        // A member's owners decide whether it is an outer root, which owner its copy joins and which external owners
        // hold the copy too, so they come from the recorded owner read.
        val owners = hashMapOf<ResourceId, List<ResourceId>>()
        val pending = ArrayDeque(roots)
        while (pending.isNotEmpty()) {
            val resource = pending.removeFirst()
            if (!closure.add(resource)) continue
            require(resource in resources) { "A selected resource no longer exists." }
            capturedReads.observeInput(InputIdentity.Existence(resource))
            capturedReads.observeInput(InputIdentity.Form(ValueLocation.of(resource)))
            capturedReads.observeInput(InputIdentity.Value(ValueLocation.of(resource)))
            owners[resource] = reads.owners(resource)
            pending += reads.owned(resource)
            // What is set for it alone is part of it, though the configurations section owns that.
            pending += incoming(resource, ManagedConfigurationTargets.id).map { it.first }
        }
        val copies = closure.associateWith { operation.identities.resource("clone:${it.value.length}:${it.value}").toSkir() }
        require(copies.values.none { it in resources }) { "A copy identity already exists. Start a new operation." }
        val locations = linkedMapOf<ValueLocation, ValueLocation>()
        val contracts =
            catalog.relations
                .flatMap { listOf(it.first.id to it, it.second.id to it) }
                .toMap()

        fun retained(link: DataValue.LinkWrapper): Boolean {
            val contract = requireNotNull(contracts[link.endpoint])
            return link.value.target.resource in closure || contract.id in owning || link.endpoint == contract.first.id
        }

        fun directLink(value: DataValue): DataValue.LinkWrapper? =
            when (value) {
                is DataValue.LinkWrapper -> value
                is DataValue.NamedWrapper -> directLink(value.payload)
                else -> null
            }

        fun copyValue(
            value: DataValue,
            from: ValueLocation,
            to: ValueLocation,
        ): DataValue {
            locations[from] = to
            return when (value) {
                is DataValue.LinkWrapper -> {
                    DataValue.UNFILLED
                }

                is DataValue.NamedWrapper -> {
                    DataValue.named(value.actualType, copyValue(value.payload, from, to))
                }

                is DataValue.RecordWrapper -> {
                    DataValue.record(
                        value.fields.associate { field ->
                            field.name to
                                copyValue(field.value, from.field(field.name), to.field(field.name))
                        },
                    )
                }

                is DataValue.ListValueWrapper -> {
                    DataValue.listValue(
                        value.items.mapNotNull { item ->
                            if (directLink(item.value)?.let { !retained(it) } == true) return@mapNotNull null
                            val id = operation.identities.item("clone:${from.identityKey()}:${item.id.value.length}:${item.id.value}")
                            ListItem(id = id, value = copyValue(item.value, from.item(item.id), to.item(id)))
                        },
                    )
                }

                is DataValue.SetValueWrapper -> {
                    DataValue.setValue(
                        value.items.mapNotNull { item ->
                            if (directLink(item.value)?.let { !retained(it) } == true) return@mapNotNull null
                            val id = operation.identities.item("clone:${from.identityKey()}:${item.id.value.length}:${item.id.value}")
                            ListItem(id = id, value = copyValue(item.value, from.item(item.id), to.item(id)))
                        },
                    )
                }

                is DataValue.MapValueWrapper -> {
                    DataValue.mapValue(
                        value.rows.mapNotNull { row ->
                            if (listOf(row.key, row.value).any {
                                    directLink(it)?.let { link ->
                                        !retained(link)
                                    } == true
                                }
                            ) {
                                return@mapNotNull null
                            }
                            val id = operation.identities.item("clone:${from.identityKey()}:${row.id.value.length}:${row.id.value}")
                            MapRow(
                                id = id,
                                key = copyValue(row.key, from.item(row.id).mapKey(), to.item(id).mapKey()),
                                value = copyValue(row.value, from.item(row.id).mapValue(), to.item(id).mapValue()),
                            )
                        },
                    )
                }

                else -> {
                    value
                }
            }
        }
        val records =
            closure.associate { original ->
                val record = resources.getValue(original)
                val fields =
                    copyValue(
                        DataValue.RecordWrapper(record.payload),
                        ValueLocation.of(original),
                        ValueLocation.of(copies.getValue(original)),
                    ) as DataValue.RecordWrapper
                // Declarations get the copy's ids, and every use inside the closure points at the copied types.
                copies.getValue(original) to record.copy(fields = fields.value.fields).remappingContent(copies)
            }
        records.forEach { (id, record) -> operation.create(id.toResourceId(), record) }

        val connected = hashSetOf<LinkOccurrenceId>()
        // The links each member holds sit in its value, which the walk recorded as read.
        for (old in reads.links.values.filter { it.source in closure }) {
            if (old.id in connected) continue
            if (!retained(DataValue.createLink(endpoint = old.id.endpoint, target = old.target))) continue
            val sourceLocation = locations.getValue(old.id.location)
            val target = copies[old.target.resource] ?: old.target.resource
            val oldOpposite = old.target.opposite?.let { ValueLocation(resource = old.target.resource, path = it) }
            val oppositeLocation = oldOpposite?.takeIf { it.resource in closure }?.let(locations::getValue)
            val source =
                LinkOccurrence(
                    id = LinkOccurrenceId(endpoint = old.id.endpoint, location = sourceLocation),
                    source = sourceLocation.resource,
                    target =
                        LinkTarget(
                            resource = target,
                            opposite = oppositeLocation?.path,
                            inlet =
                                old.target.inlet?.let {
                                    copies[it]
                                        ?: it
                                },
                        ),
                )
            val counterpart =
                if (oppositeLocation != null) {
                    val contract = contracts.getValue(old.id.endpoint)
                    val endpoint = contract.oppositeOf(old.id.endpoint).id
                    connected += LinkOccurrenceId(endpoint = endpoint, location = requireNotNull(oldOpposite))
                    CounterpartChoice.ExistingWrapper(source.inverseAt(endpoint, oppositeLocation))
                } else {
                    relations.counterpartFor(source, target, operation.choices)
                }
            operation.connect(ConnectIntent(source = source, target = target, counterpart = counterpart, inlet = source.target.inlet))
            connected += old.id
        }

        // Ownership can be authored only on the external owner, with no inverse field on a copied root. The owner reads
        // of the walk above recorded every ownership into the closure.
        val heldFromOutside =
            closure
                .flatMap { owned -> owning.flatMap { reads.linksAt(owned, it, TraversalDirection.REVERSE) } }
                // A configuration chosen for the original counts for the copy too.
                .plus(closure.flatMap { incoming(it, ConfigurationTargets.id) })
                .filter { it.first !in closure }
                .distinct()
                .sortedByKeyOnce(::projectionKey)
        heldFromOutside.filter { it.secondLocation == null }.forEach { edge ->
            val oldPath = requireNotNull(edge.firstLocation)
            require(oldPath.segments.lastOrNull() is PathSegment.ItemWrapper) {
                "The external owner cannot hold an additional copy in its scalar ownership field."
            }
            val parent = ValuePath(segments = oldPath.segments.dropLast(1))
            val fresh = operation.identities.item("clone-owner:${ValueLocation.of(edge.first, oldPath).identityKey()}")
            val at = ValueLocation.of(edge.first, parent.item(fresh))
            val endpoint =
                catalog.relations
                    .single { it.id == edge.contract }
                    .first.id
            val target = copies.getValue(edge.second)
            operation.connect(
                ConnectIntent(
                    source =
                        LinkOccurrence(
                            id = LinkOccurrenceId(endpoint = endpoint, location = at),
                            source = edge.first,
                            target = LinkTarget(resource = target, opposite = null, inlet = null),
                        ),
                    target = target,
                    counterpart = null,
                    inlet = null,
                ),
            )
        }

        heldFromOutside
            .filter { it.contract == ConfigurationTargets.id }
            .map { it.first }
            .distinct()
            .forEach { importCopies(it, closure, copies) }

        // Copied roots join their originals' owners, whose layout places them. Only the realm root has no owner, and it
        // is never duplicated, so a root without one has no layout to join.
        val outerRoots = closure.filter { resource -> owners.getValue(resource).none { it in closure } }
        outerRoots
            .groupBy { resource -> owners.getValue(resource).singleOrNull() }
            .forEach { (owner, originals) ->
                if (owner != null) with(layouts) { originals.map(copies::getValue).placeIn(owner, null) }
            }
        return roots.map(copies::getValue)
    }

    /** A configuration can only be for a book it imports, so [set] imports the copy of each book it imports by name. */
    context(operation: OperationPreparation)
    private suspend fun importCopies(
        set: ResourceId,
        originals: Set<ResourceId>,
        copies: Map<ResourceId, ResourceId>,
    ) {
        val lines = ValueLocation.of(set).field(Importer::imports.name).field(Imports::books.name)
        originals.filter { book -> incoming(book, BookImports.id).any { it.first == set } }.forEach { book ->
            val copy = LinkTarget(resource = copies.getValue(book), opposite = null, inlet = null)
            val line =
                DataValue.record(
                    BookImport::book.name to DataValue.createLink(endpoint = BookImports.contract.first.id, target = copy),
                    BookImport::shortName.name to DataValue.StringValueWrapper(""),
                )
            operation.insert(boundCollectionPath(lines), null, DataValue.named(BookImportDefinition.use, line))
        }
    }
}

private fun ValueLocation.identityKey(): String =
    "${resource.value.length}:${resource.value}" +
        path.segments.joinToString("") { segment ->
            when (segment) {
                is PathSegment.FieldWrapper -> "f${segment.name.length}:${segment.name}"
                is PathSegment.ItemWrapper -> "i${segment.id.value.length}:${segment.id.value}"
                PathSegment.MAP_KEY -> "k"
                PathSegment.MAP_VALUE -> "v"
                else -> unknownVariant(segment)
            }
        }

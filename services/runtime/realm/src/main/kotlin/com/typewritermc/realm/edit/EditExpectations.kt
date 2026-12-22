package com.typewritermc.realm.edit

import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.links
import com.typewritermc.authoring.of
import com.typewritermc.realm.authoring.AuthoringFacts
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unknownVariant
import skirout.editor.v1.authoring.CounterpartChoice
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring.RelationProjectionDelta
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** Derives mandatory guards independently of client supplied expectations. */
internal fun AuthoringFacts.requiredExpectations(
    edit: PreparedEdit,
    plan: AuthoringMutationPlan? = null,
): List<EditExpectation> {
    val required = linkedSetOf<EditExpectation>()

    fun expectValue(at: ValueLocation) {
        required += EditExpectation.createValue(at = at, expected = value(at))
    }

    fun expectResource(id: ResourceId) {
        required += EditExpectation.createResource(id = id, expected = resource(id))
    }

    fun expectExists(at: ValueLocation) {
        required += EditExpectation.createExists(at = at, expected = exists(at))
    }

    // A write's place: its resource, the configuration along its path and every item the path passes through. A list
    // operation guards only the items it names, never the whole list, so two authors adding to one list both commit.
    fun path(at: ValueLocation) {
        expectExists(ValueLocation.of(at.resource))
        for (length in 0..at.path.segments.size) {
            val parent = at.copy(path = ValuePath(segments = at.path.segments.take(length)))
            required += EditExpectation.createConfiguration(at = parent, expected = configuration(parent))
            if (parent.path.segments.lastOrNull() is PathSegment.ItemWrapper) expectExists(parent)
        }
    }

    edit.intents.forEach { intent ->
        when (intent) {
            is EditIntent.CreateResourceWrapper -> {
                expectExists(ValueLocation.of(intent.value.id))
            }

            is EditIntent.DeleteResourceWrapper -> {
                expectResource(intent.value.id)
            }

            is EditIntent.UnsetFieldWrapper -> {
                path(intent.value)
                expectValue(intent.value)
                // A concurrent reset can turn this into a deletion. Guard the local patch that decided the preview.
                val id = intent.value.resource
                if (intent.value.resetsContribution() && resource(id)?.managedKey() != null) {
                    expectValue(ValueLocation.of(id).field("values"))
                }
            }

            is EditIntent.SetValueWrapper -> {
                path(intent.value.at)
                expectValue(intent.value.at)
            }

            is EditIntent.InsertWrapper -> {
                path(intent.value.at)
                intent.value.after?.let { expectExists(intent.value.at.item(it)) }
            }

            is EditIntent.RemoveWrapper -> {
                path(intent.value.at)
                expectExists(intent.value.at.item(intent.value.item))
            }

            is EditIntent.MoveWrapper -> {
                path(intent.value.at)
                expectExists(intent.value.at.item(intent.value.item))
                intent.value.after?.let { expectExists(intent.value.at.item(it)) }
            }

            is EditIntent.ConnectRelationWrapper -> {
                path(intent.value.source.id.location)
                expectValue(intent.value.source.id.location)
                path(ValueLocation.of(intent.value.target))
                when (val counterpart = intent.value.counterpart) {
                    null -> {
                        Unit
                    }

                    is CounterpartChoice.ExistingWrapper -> {
                        path(counterpart.value.id.location)
                        expectValue(counterpart.value.id.location)
                    }

                    is CounterpartChoice.NewWrapper -> {
                        // A new counterpart joins a collection as a new item, naming none; in a single slot it replaces
                        // what the slot holds.
                        path(counterpart.value.containing)
                        if (value(counterpart.value.containing).itemsOrNull() == null) expectValue(counterpart.value.containing)
                    }

                    else -> {
                        unknownVariant(counterpart)
                    }
                }
            }

            is EditIntent.DisconnectRelationWrapper -> {
                path(intent.value.location)
                expectValue(intent.value.location)
            }

            is EditIntent.RetagWrapper -> {
                path(intent.value.at)
                expectValue(intent.value.at)
            }

            is EditIntent.ConfigureResourceWrapper -> {
                expectResource(intent.value.resource)
            }

            is EditIntent.SetTypesWrapper -> {
                expectExists(ValueLocation.of(intent.value.resource))
                required += EditExpectation.createTypes(resource = intent.value.resource, expected = types(intent.value.resource))
            }

            else -> {
                unknownVariant(intent)
            }
        }
    }
    plan?.removedResources?.forEach(::expectResource)
    plan?.resources?.forEach { (id, record) ->
        val key = record.managedKey()
        if (key != null && key != resource(id)?.managedKey()) required += key.expectation(this)
    }
    // What a deletion cascades to or is restricted by is what it read, so a link added there since refuses it.
    plan?.deletionReads?.forEach { read ->
        required += EditExpectation.links(read.resource, read.relation, read.direction, links(read.resource, read.relation, read.direction))
    }
    // A link the save changed is guarded at each end it wrote: replay also rewrites counterparts no intent names, such
    // as a link a delete clears, and the save relies on what it replaced there. An end it did not write is the link's
    // own state, which a changed verdict leaves a finding and never refuses, so it needs no guard.
    val delta = plan?.relations ?: RelationProjectionDelta(removals = emptyList(), created = emptyList())
    val written = plan?.let { WrittenRows.of(::resource, it.resources) }
    (delta.removals + delta.created).forEach { edge ->
        listOfNotNull(
            edge.firstLocation?.let { ValueLocation.of(edge.first, it) },
            edge.secondLocation?.let { ValueLocation.of(edge.second, it) },
        ).filter { written != null && it in written }
            .forEach { at ->
                path(at)
                expectValue(at)
            }
    }
    return required.toList()
}

/**
 * What fact this expectation guards, regardless of the value it expects: two expectations with equal keys guard the
 * same fact. As a key, a set of expectations is checked against another in one pass instead of pair by pair.
 */
internal fun EditExpectation.factKey(): Any =
    when (this) {
        is EditExpectation.ValueWrapper -> {
            listOf("value", value.at)
        }

        is EditExpectation.ResourceWrapper -> {
            listOf("resource", value.id)
        }

        is EditExpectation.ExistsWrapper -> {
            listOf("exists", value.at)
        }

        is EditExpectation.ConfigurationWrapper -> {
            listOf("configuration", value.at)
        }

        is EditExpectation.ResourceIdsWrapper -> {
            listOf("resource_ids")
        }

        is EditExpectation.LinksWrapper -> {
            listOf("links", value.resource, value.contract, value.direction)
        }

        is EditExpectation.TypesWrapper -> {
            listOf("types", value.resource)
        }

        else -> {
            unknownVariant(this)
        }
    }

package com.typewritermc.realm.edit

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
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** Derives mandatory guards independently of client supplied expectations. */
internal fun AuthoringFacts.requiredExpectations(
    edit: PreparedEdit,
    relations: Set<RelationId>,
    plan: AuthoringMutationPlan? = null,
): List<EditExpectation> {
    val required = linkedSetOf<EditExpectation>()

    fun expectValue(at: ValueLocation) {
        required += EditExpectation.createValue(at = at, expected = value(at))
    }

    fun expectResource(id: ResourceId) {
        required += EditExpectation.createResource(id = id, expected = resource(id))
    }

    fun path(at: ValueLocation) {
        required += EditExpectation.createResourceExists(id = at.resource, expected = resource(at.resource) != null)
        for (length in 0..at.path.segments.size) {
            val parent = at.copy(path = ValuePath(segments = at.path.segments.take(length)))
            required += EditExpectation.createConfiguration(at = parent, expected = configuration(parent))
        }
    }

    fun links(id: ResourceId) {
        relations.forEach { relation ->
            required += EditExpectation.links(id, relation, TraversalDirection.BOTH, links(id, relation, TraversalDirection.BOTH))
        }
    }

    edit.intents.forEach { intent ->
        when (intent) {
            is EditIntent.CreateResourceWrapper -> {
                required += EditExpectation.createResourceExists(id = intent.value.id, expected = resource(intent.value.id) != null)
            }

            is EditIntent.DeleteResourceWrapper -> {
                expectResource(intent.value.id)
                links(intent.value.id)
            }

            is EditIntent.SetValueWrapper -> {
                path(intent.value.at)
                expectValue(intent.value.at)
            }

            is EditIntent.InsertWrapper -> {
                path(intent.value.at)
                expectValue(intent.value.at)
            }

            is EditIntent.RemoveWrapper -> {
                path(intent.value.at)
                expectValue(intent.value.at)
            }

            is EditIntent.MoveWrapper -> {
                path(intent.value.at)
                expectValue(intent.value.at)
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
                        path(counterpart.value.containing)
                        expectValue(counterpart.value.containing)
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
                required +=
                    EditExpectation.createResourceExists(id = intent.value.resource, expected = resource(intent.value.resource) != null)
                required += EditExpectation.createTypes(resource = intent.value.resource, expected = types(intent.value.resource))
            }

            else -> {
                unknownVariant(intent)
            }
        }
    }
    plan?.removedResources?.forEach {
        expectResource(it)
        links(it)
    }
    val delta = plan?.relations ?: RelationProjectionDelta(removals = emptyList(), created = emptyList())
    (delta.removals + delta.created).forEach { edge ->
        listOfNotNull(
            edge.firstLocation?.let { ValueLocation.of(edge.first, it) },
            edge.secondLocation?.let { ValueLocation.of(edge.second, it) },
        ).forEach { at ->
            // A link inside a collection item guards that item alone, as an insert guards only its own place: two
            // authors adding members to one collection both commit.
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

        is EditExpectation.ResourceExistsWrapper -> {
            listOf("resource_exists", value.id)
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

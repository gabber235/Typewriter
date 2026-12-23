package com.typewritermc.realm.routes

import com.typewritermc.authoring.field
import com.typewritermc.authoring.root
import com.typewritermc.realm.authoring.TEST_DEFINITIONS
import com.typewritermc.realm.authoring.TEST_TYPE
import com.typewritermc.realm.collection.RESOURCE
import com.typewritermc.realm.collection.ROW
import com.typewritermc.realm.collection.call
import com.typewritermc.realm.collection.isAfter
import com.typewritermc.realm.collection.rowField
import com.typewritermc.realm.collection.things
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.namedBy
import com.typewritermc.types.template
import skirout.editor.v1.catalog.PresentationMaterial
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.collection.CollectionFilter
import skirout.editor.v1.collection.CollectionFilterInput
import skirout.editor.v1.collection.CollectionFilterValue
import skirout.editor.v1.collection.CollectionReadSource
import skirout.editor.v1.collection.ProjectedCollection
import skirout.editor.v1.collection.PublishedCollection
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.presentation.CollectionSearchProvider
import skirout.editor.v1.presentation.MergedSearchProvider
import skirout.editor.v1.presentation.PresentationDependencies
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.presentation.PresentationNode
import skirout.editor.v1.presentation.SearchControl
import skirout.editor.v1.presentation.SearchProvider
import skirout.editor.v1.presentation.SectionSearchProvider
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ExpressionBindingId
import skirout.editor.v1.type_catalog.PresentationId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

private val PICKER = PresentationId(namespace = "test", name = "picker")

/** The resource the picker belongs to, and the text typed into it. */
internal val SUBJECT = ExpressionBindingId(value = "subject")
internal val TYPED = ExpressionBindingId(value = "typed")

/** Things that count more than the subject does. */
internal val aboveSubject = isAfter(rowField("count"), ExpressionNode.createInput(binding = SUBJECT, path = ValuePath.root.field("count")))

/** Things whose name comes after the typed text. */
internal val afterTyped = isAfter(rowField("name"), ExpressionNode.createInput(binding = TYPED, path = ValuePath.root))

/** A condition that only the panel can evaluate. */
internal val formatted = call("number.format", rowField("count"))

/**
 * Things named by their name, which can be chosen once they count something. One picker publishes them as `things`, keyed
 * by resource, and as `names`, keyed by name, and searches both. No picker filters `things` by anything else.
 */
internal val projectedCatalog =
    DefinitionCatalog(
        TEST_DEFINITIONS,
        displays = namedBy("name"),
        presentationMaterials =
            listOf(
                PresentationMaterial.partial(
                    provider = PICKER,
                    role = PresentationRole.INSPECTOR,
                    subject = TEST_TYPE.template(),
                    layout =
                        PresentationNode.partial(
                            element =
                                PresentationElement.SearchInputWrapper(
                                    SearchControl.partial(
                                        provider =
                                            SearchProvider.MergeWrapper(
                                                MergedSearchProvider(
                                                    children =
                                                        listOf(
                                                            searchOf("things", aboveSubject),
                                                            SearchProvider.SectionWrapper(
                                                                SectionSearchProvider.partial(child = searchOf("things", afterTyped)),
                                                            ),
                                                            searchOf("things", formatted),
                                                            searchOf("names", where = null),
                                                        ),
                                                ),
                                            ),
                                    ),
                                ),
                        ),
                    dependencies =
                        PresentationDependencies.partial(
                            collections = listOf(things(), things(key = rowField("name")).copy(sourceId = "names")),
                        ),
                ),
            ),
    )

private fun searchOf(
    sourceId: String,
    where: ExpressionNode?,
): SearchProvider = SearchProvider.CollectionWrapper(CollectionSearchProvider.partial(sourceId = sourceId, where = where))

/** The rows of [sourceId] that [where] keeps when its inputs hold [inputs]. */
internal fun projected(
    sourceId: String = "things",
    where: ExpressionNode? = null,
    vararg inputs: Pair<ExpressionBindingId, CollectionFilterValue>,
): CollectionReadSource =
    CollectionReadSource.ProjectedWrapper(
        ProjectedCollection(
            collection =
                PublishedCollection(
                    provider = PICKER,
                    role = PresentationRole.INSPECTOR,
                    subject = TEST_TYPE.template(),
                    sourceId = sourceId,
                ),
            filter =
                where?.let {
                    CollectionFilter(where = it, inputs = inputs.map { (id, value) -> CollectionFilterInput(binding = id, value = value) })
                },
        ),
    )

/** Holds [text] itself. */
internal fun holding(text: String) = CollectionFilterValue.ValueWrapper(DataValue.StringValueWrapper(text))

/** Holds whatever the resource [id] holds in the read's own view. */
internal fun stored(id: String) =
    CollectionFilterValue.LocationWrapper(ValueLocation(resource = ResourceId(value = id), path = ValuePath.root))

/** The bindings the Realm fills in itself. */
internal val rowBindings = listOf(ROW, RESOURCE)

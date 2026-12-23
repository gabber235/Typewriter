package com.typewritermc.realm.routes

import com.typewritermc.authoring.item
import com.typewritermc.authoring.root
import com.typewritermc.realm.edit.ACYCLIC_FAMILY
import com.typewritermc.realm.edit.HOLDER
import com.typewritermc.realm.edit.NODE
import com.typewritermc.realm.edit.PAIR_FIRST
import com.typewritermc.realm.edit.manyRelation
import com.typewritermc.realm.edit.nodeDefinitions
import com.typewritermc.realm.edit.pairRelation
import com.typewritermc.realm.edit.path
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.namedBy
import com.typewritermc.testkit.definitions
import com.typewritermc.types.ResourceIdDefinition
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.qualified
import com.typewritermc.types.template
import skirout.editor.v1.catalog.PresentationMaterial
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.collection.CollectionReadSource
import skirout.editor.v1.collection.LinkTargetCollection
import skirout.editor.v1.collection.PublishedCollection
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.expression.OperationId
import skirout.editor.v1.presentation.BindingDeclaration
import skirout.editor.v1.presentation.PresentationCollectionDefinition
import skirout.editor.v1.presentation.PresentationCollectionProjection
import skirout.editor.v1.presentation.PresentationCollectionProjectionField
import skirout.editor.v1.presentation.PresentationCollectionProjectionValue
import skirout.editor.v1.presentation.PresentationDependencies
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ExpressionBindingId
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.PresentationId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

private val HOLDER_LINK = TypeDefinitionId.qualified("test", "holder_link")
private val PROVIDER = PresentationId(namespace = "test", name = "node")
private val ROW = ExpressionBindingId(value = "collection.targets.row")
private val RESOURCE = ExpressionBindingId(value = "collection.targets.resource")

/**
 * Nodes named by their label. `manyFirst` and `manySecond` are the ends of an acyclic relation, `first` accepts every
 * resource, and `keeper` accepts holders alone. The inspector and the item presentation of a node both publish a
 * collection called `targets`: the inspector's lets a creator choose nodes labelled open, the item's nodes labelled shut.
 */
internal val linkTargetCatalog =
    DefinitionCatalog(
        nodeDefinitions(extraFields = { field("keeper", HOLDER_LINK.template()) }) +
            definitions { link(HOLDER_LINK, PAIR_FIRST, HOLDER.template()) },
        relations = listOf(pairRelation(), manyRelation(families = ACYCLIC_FAMILY)),
        displays = namedBy("label"),
        presentationMaterials =
            listOf(material(PresentationRole.INSPECTOR, chosenWhen = "open"), material(PresentationRole.ITEM, chosenWhen = "shut")),
    )

/** What the link at [link] can select, narrowed as the arguments say. */
internal fun linkTargets(
    link: ValueLocation,
    collection: PublishedCollection? = null,
): CollectionReadSource = CollectionReadSource.LinkTargetsWrapper(LinkTargetCollection(link = link, collection = collection))

/** The collection [sourceId] of the presentation a node has in [role]. */
internal fun nodeCollection(
    role: PresentationRole,
    sourceId: String = "targets",
) = PublishedCollection(provider = PROVIDER, role = role, subject = NODE.template(), sourceId = sourceId)

/** An item of the list [field] of [resource] that nothing stores yet. */
internal fun newItem(
    resource: ResourceId,
    field: String,
): ValueLocation = ValueLocation(resource = resource, path = path(field).item(ItemId(value = "not-written-yet")))

private fun material(
    role: PresentationRole,
    chosenWhen: String,
) = PresentationMaterial.partial(
    provider = PROVIDER,
    role = role,
    subject = NODE.template(),
    dependencies = PresentationDependencies.partial(collections = listOf(nodesLabelled(chosenWhen))),
)

/** Every node with its label, where a creator can choose the nodes labelled [label]. */
private fun nodesLabelled(label: String) =
    PresentationCollectionDefinition(
        sourceId = "targets",
        rowBinding = BindingDeclaration(id = ROW, type = NODE.template()),
        key = ExpressionNode.createInput(binding = RESOURCE, path = ValuePath.root),
        selectability =
            ExpressionNode.createCall(
                operation = OperationId(value = "value.equals"),
                typeArguments = emptyList(),
                arguments =
                    listOf(
                        ExpressionNode.createInput(binding = ROW, path = path("label")),
                        ExpressionNode.LiteralWrapper(DataValue.StringValueWrapper(label)),
                    ),
            ),
        relations = emptyList(),
        projection =
            PresentationCollectionProjection(
                root = NODE.namedTemplate(),
                resourceBinding = BindingDeclaration(id = RESOURCE, type = ResourceIdDefinition.id.template()),
                fields =
                    listOf(
                        PresentationCollectionProjectionField(
                            target = path("label"),
                            source = PresentationCollectionProjectionValue.ContentWrapper(path("label")),
                        ),
                    ),
            ),
    )

package com.typewritermc.types

import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeParameter

/**
 * Builtin definitions every catalog contains: the collections, the Int range `a..b` makes, and the address of a saved field.
 *
 * Each builtin is an object owning its id, the same shape as a generated `XDefinition`, so generated code
 * references `StandardTypes.List.id` like any other definition owner.
 */
object StandardTypes {
    /** The supplied fields of one concrete record. Its schema follows the applied argument. */
    object Patch {
        val id: TypeDefinitionId = TypeDefinitionId.qualified("typewriter", "Patch")
    }

    object List {
        val id: TypeDefinitionId = TypeDefinitionId.qualified("typewriter", "List")
    }

    object Set {
        val id: TypeDefinitionId = TypeDefinitionId.qualified("typewriter", "Set")
    }

    object Map {
        val id: TypeDefinitionId = TypeDefinitionId.qualified("typewriter", "Map")
    }

    /** Kotlin's `IntRange`: every Int from [first] to [last], both included; empty when last is smaller. */
    object IntRange {
        val id: TypeDefinitionId = TypeDefinitionId.qualified("typewriter", "IntRange")
    }

    /**
     * The SDK's `BoundPath<T>`: the address of one saved field that takes a T. It says where, and permits nothing.
     */
    object BoundPath {
        val id: TypeDefinitionId = TypeDefinitionId.qualified("typewriter", "BoundPath")
    }

    val list: TypeDefinitionId get() = List.id
    val set: TypeDefinitionId get() = Set.id
    val map: TypeDefinitionId get() = Map.id
    val intRange: TypeDefinitionId get() = IntRange.id

    private val listItem = parameter(list, 0, "T")
    private val setItem = parameter(set, 0, "T")
    private val mapKey = parameter(map, 0, "K")
    private val mapValue = parameter(map, 1, "V")

    val definitions: kotlin.collections.List<TypeDefinition> =
        listOf(
            TypeDefinition(
                id = Patch.id,
                parameters = listOf(parameter(Patch.id, 0, "T")),
                representation = RepresentationTemplate.createRecord(fields = emptyList(), form = RecordForm.CONCRETE),
                parents = emptyList(),
            ),
            TypeDefinition(
                id = list,
                parameters = listOf(listItem),
                representation = RepresentationTemplate.createSequence(item = listItem.key.template, kind = CollectionKind.LIST),
                parents = emptyList(),
            ),
            TypeDefinition(
                id = set,
                parameters = listOf(setItem),
                representation = RepresentationTemplate.createSequence(item = setItem.key.template, kind = CollectionKind.SET),
                parents = emptyList(),
            ),
            TypeDefinition(
                id = map,
                parameters = listOf(mapKey, mapValue),
                representation = RepresentationTemplate.createMapping(key = mapKey.key.template, value = mapValue.key.template),
                parents = emptyList(),
            ),
            TypeDefinition(
                id = intRange,
                parameters = emptyList(),
                representation =
                    RepresentationTemplate.createRecord(
                        fields = listOf("first", "last").map(::intRangeBound),
                        form = RecordForm.CONCRETE,
                    ),
                parents = emptyList(),
            ),
            TypeDefinition(
                id = BoundPath.id,
                parameters = listOf(parameter(BoundPath.id, 0, "T")),
                representation = RepresentationTemplate.createScalar(kind = ScalarKind.VALUE_LOCATION),
                parents = emptyList(),
            ),
        )

    private fun intRangeBound(name: String) =
        FieldDeclaration(
            owner = FieldOwner(definition = intRange, name = name),
            type = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).template,
            overrides = emptyList(),
            fallback = null,
        )

    private fun parameter(
        owner: TypeDefinitionId,
        index: Int,
        name: String,
    ) = TypeParameter(key = ParameterKey(owner = owner, index = index), name = name, bounds = emptyList(), derived = false)
}

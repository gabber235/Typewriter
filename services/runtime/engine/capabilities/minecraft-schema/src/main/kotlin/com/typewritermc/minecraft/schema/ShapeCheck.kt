package com.typewritermc.minecraft.schema

import java.util.Collections
import java.util.IdentityHashMap

/** Compares the reviewed [shapes] with the pinned [schema] and with the components each release really has. */
class ShapeCheck(
    private val shapes: Shapes,
    private val schema: Schema,
    private val releases: Map<Release, Set<String>>,
) {
    private val found = LinkedHashMap<String, MutableList<Release>>()

    // Equal deviations on different fields must each justify themselves.
    private val useful = Collections.newSetFromMap(IdentityHashMap<Deviation, Boolean>())

    /** Everything that differs, each with the releases where it does. Without any, the sources can be written. */
    fun problems(): List<String> {
        if (shapes.releases != releases.keys.toList()) {
            return listOf("The shapes cover ${shapes.releases}, but the pinned registries are of ${releases.keys}.")
        }
        val unused = unusedNames().map { "`$it`: no component uses this." }
        val unknown = shapes.byPath.filterKeys { it !in schema.types }
        if (unknown.isNotEmpty()) return unknown.map { (path, shape) -> "`${shape.name}`: the schema has no `$path`." } + unused
        for ((release, present) in releases) compare(release, present)
        return found.map { (problem, where) -> "$problem (${where.written()})." } +
            uselessDeviations() +
            unused
    }

    private fun compare(
        release: Release,
        present: Set<String>,
    ) {
        val saved = SchemaSignatures(schema, shapes, release)
        val described = ShapeSignatures(shapes, release, useful)
        comparePresence(release, present)
        for (component in shapes.components) {
            val node = schema.components[component.key]
            compare(component.key, release, described.of(component), node?.let(saved::of) ?: NONE)
        }
        for ((path, shape) in shapes.byPath) {
            val inside = saved.inside(path)
            when (shape) {
                is Choice -> compare(shape.name, release, described.of(shape), inside)
                is Record -> compare(shape.name, release, described.body(shape.fields), inside)
                is Variants -> compare(shape, release, inside)
                else -> Unit
            }
        }
        shapes.shapes.values
            .filterIsInstance<Keyed>()
            .forEach { compareCases(it.name, it.dispatcher, it.cases, release) }
    }

    private fun compare(
        shape: Variants,
        release: Release,
        saved: String,
    ) {
        val fields = "{...${shape.dispatcher};type:"
        if (!saved.startsWith(fields)) report("`${shape.name}`: described with only a type, but the schema says `$saved`", release)
        compareCases(shape.name, shape.dispatcher, shape.cases, release)
    }

    private fun comparePresence(
        release: Release,
        present: Set<String>,
    ) {
        val described = shapes.components.associateBy { it.key }
        for (key in present - described.keys - shapes.unsaved.keys) report("`$key`: nobody described this component", release)
        for ((key, component) in described) {
            val isDescribed = release in component.span
            if (isDescribed && key !in present) report("`$key`: described as present, but the registry lacks it", release)
            if (!isDescribed && key in present) report("`$key`: described as absent, but the registry has it", release)
        }
    }

    private fun compareCases(
        name: String,
        dispatcher: String,
        cases: List<Case>,
        release: Release,
    ) {
        val nodes = schema.dispatchers.getValue(dispatcher).filterKeys { !it.startsWith('%') }
        val described = cases.associateBy { checkNotNull(it.wire) }
        for (wire in (nodes.keys + described.keys).sorted()) {
            val own = described[wire]?.let { ShapeSignatures(shapes, release, useful).of(it) } ?: NONE
            compare("$name $wire", release, own, nodes[wire]?.let { SchemaSignatures(schema, shapes, release).of(it) } ?: NONE)
        }
    }

    private fun compare(
        name: String,
        release: Release,
        described: String,
        saved: String,
    ) {
        if (described != saved) report("`$name`: described as `$described`, but the schema says `$saved`", release)
    }

    private fun report(
        problem: String,
        release: Release,
    ) {
        found.getOrPut(problem, ::mutableListOf) += release
    }

    private fun List<Release>.written(): String = if (size == 1) "${single()}" else "${first()} to ${last()}"

    private fun uselessDeviations(): List<String> =
        shapes.deviations().flatMap { (name, deviations) ->
            deviations.filterNot { it in useful }.map { "`$name`: the deviation `${it.signature}` says what the shape says already." }
        }

    private fun unusedNames(): List<String> {
        val used = shapes.usedNames()
        return (shapes.shapes.keys + shapes.keys.keys).filter { it !in used }
    }
}

private fun Shapes.deviations(): List<Pair<String, List<Deviation>>> =
    components.map { it.key to it.deviations } + ownFields().map { (name, field) -> name to field.deviations }

/** Every described field, with the name of what it belongs to. */
private fun Shapes.ownFields(): List<Pair<String, Field>> =
    components.flatMap { component -> component.fields.map { component.key to it } } +
        shapes.values.flatMap { shape -> shape.ownFields().map { shape.name to it } }

private fun Shape.ownFields(): List<Field> =
    when (this) {
        is Record -> fields
        is Either -> cases.flatMap(Case::fields)
        is Variants -> cases.flatMap(Case::fields)
        is Keyed -> (cases + rest).flatMap(Case::fields)
        is Choice, is Group, is ListTest -> emptyList()
    }

private fun Shapes.usedNames(): Set<String> {
    val types = ownFields().map { (_, field) -> field.type } + shapes.values.filterIsInstance<ListTest>().map { it.element }
    val direct = types.flatMap(Type::names).toMutableSet()
    if ("tests" in direct) direct += shapes.values.filterIsInstance<Keyed>().map { it.name }
    if ("payload" in direct) direct += keys.values.filter { key -> types.any { key.registry in it.names() } }.map { it.name }
    val groups = shapes.values.filterIsInstance<Group>().filter { it.name in direct }
    return direct + groups.flatMap { listOf(it.key, it.tag) }
}

private fun Type.names(): List<String> = arguments.flatMap(Type::names) + name

package com.typewritermc.minecraft.schema

/** Writes the types of the Minecraft capability: what a creator edits and an entry holds. */
internal class RecordWriter(
    private val shapes: Shapes,
) {
    private val reach = Reach(shapes)
    private val names = shapes.importable()

    /** Each file by its path below the source folder. */
    fun files(): Map<String, String> =
        mapOf(
            ITEM_PACKAGE.path("GameItemParts") to sourceFile(ITEM_PACKAGE, names) { shapes.records().forEach { shape(it) } },
            ITEM_PACKAGE.path("GameItemComponents") to
                sourceFile(ITEM_PACKAGE, names) { shapes.components.filterNot { it.isHandwritten }.forEach { component(it) } },
            KEY_PACKAGE.path("GameItemKeys") to sourceFile(KEY_PACKAGE, names) { keys() },
        )

    private fun Code.keys() {
        val added = shapes.keys.values.filter { it.added != null }
        added.forEach { key(it, checkNotNull(it.added)) }
        line("/** The keys only item components need. */")
        block("internal val ITEM_KEYS: List<KeyKind<*>> =", "    )") {
            block("listOf(", "") { added.forEach { line("${it.name},") } }
        }
    }

    private fun Code.key(
        key: Key,
        added: AddedKey,
    ) {
        line("/** ${added.note} */")
        line("@JvmInline")
        line("@TypewriterType(id = \"${typeId(key.name)}\")")
        line("value class ${key.name}(")
        line("    val key: String,")
        block(") {") {
            block("init {") { line("requireFull(key)") }
            line()
            val flags = listOfNotNull("open = true".takeIf { added.isOpen }, "tag = true".takeIf { key.isTag })
            val arguments = listOf("\"${added.label}\"", "\"${added.example}\"", "::${key.name}") + flags
            line("companion object : KeyKind<${key.name}>(${arguments.joinToString()})")
        }
        line()
    }

    private fun Code.shape(shape: Shape) {
        when (shape) {
            is Choice -> if (!shape.isHandwritten) choice(shape)
            is Group -> group(shape)
            is Record -> record(shape)
            is Either, is Variants, is Keyed -> oneOf(shape, checkNotNull(shape.cases()))
            is ListTest -> error("`${shape.name}` was not written out.")
        }
    }

    private fun Code.choice(choice: Choice) {
        val values = choice.values.groupBy { it.name }
        annotated(choice.name, choice.note)
        line("enum class ${choice.name} { ${values.keys.joinToString()} }")
        line()
        if (!reach.hasLimits(choice.name)) return
        limits(choice.name) {
            block("when (this) {") {
                for ((name, saved) in values) {
                    val span = Span(saved.first().span.since, saved.last().span.before)
                    val reasons = listOf("only(\"${name.words().trim()}\", true, version${span.arguments()})").takeUnless { span.isAlways }
                    line("${choice.name}.$name -> ${reasons.orEmpty().summed()}")
                }
            }
        }
    }

    private fun Code.group(group: Group) {
        annotated(group.name, group.note)
        block("sealed interface ${group.name} {") {
            line("/** Every one a server has in this [tag]. */")
            line("data class Tagged(val tag: ${group.tag}) : ${group.name}")
            line()
            line("/** Exactly these [keys]. */")
            line("data class Listed(val keys: List<${group.key}>) : ${group.name}")
        }
        line()
    }

    private fun Code.record(record: Record) {
        annotated(record.name, record.note, record.fields)
        dataClass(record.name, record.fields, parent = null) {}
        if (reach.hasLimits(record.name)) limits(record.name) { line(reach.limits(record.fields).summed()) }
        if (reach.holdsItems(record.name)) mapHeld(record.name) { line(copied(record.fields)) }
        authoring(record.name, record.fields)
    }

    private fun Code.oneOf(
        shape: Shape,
        cases: List<Case>,
    ) {
        annotated(shape.name, shape.note)
        block("sealed interface ${shape.name} {") {
            for (case in cases) {
                doc(case.note, case.fields)
                display(case.note, case.icon)
                dataClass(case.name, case.fields, parent = shape.name) {
                    if (shape is Keyed && case == shape.rest) line(ONLY_UNTESTED)
                }
            }
            if (shape is Keyed) {
                block("private companion object {") {
                    line("val TESTED = setOf(${shape.cases.joinToString { "\"minecraft:${it.wire}\"" }})")
                }
            }
        }
        line()
        reachOfCases(shape, cases)
        cases.forEach { authoring(shape.name + it.name, it.fields) }
    }

    private fun Code.reachOfCases(
        shape: Shape,
        cases: List<Case>,
    ) {
        if (reach.hasLimits(shape.name)) {
            limits(shape.name) {
                block("when (this) {") { cases.forEach { line("is ${shape.name}.${it.name} -> ${caseLimits(it).summed()}") } }
            }
        }
        if (reach.holdsItems(shape.name)) {
            mapHeld(shape.name) {
                block("when (this) {") { cases.forEach { line("is ${shape.name}.${it.name} -> ${copied(it.fields)}") } }
            }
        }
    }

    private fun caseLimits(case: Case): List<String> =
        buildList {
            if (!case.span.isAlways) add("only(\"${case.name.words().trim()} form\", true, version${case.span.arguments()})")
            if (case.bare != null) {
                val what = case.bare.field
                add("needed(\"${what.words()}\", $what != null, version, before = ${case.bare.before.kotlin()})")
            }
            addAll(reach.limits(case.fields))
        }

    /** A copy in which `change` was applied to the items in [fields]. */
    private fun copied(fields: List<Field>): String {
        val changed = reach.mapHeld(fields)
        return if (changed.isEmpty()) "this" else "copy(${changed.joinToString()})"
    }

    private fun Code.component(component: Component) {
        annotated(component.name, component.note, component.fields)
        display(component.note, component.icon)
        val isObject = component.fields.isEmpty()
        dataClass(component.name, component.fields, parent = "ItemComponent") {
            line("override fun address() = ${if (isObject) "Address" else "Companion"}")
            line()
            val limits = reach.limits(component.fields)
            if (limits.isNotEmpty()) {
                line("override fun limits(version: GameVersion, beside: ItemComponents): List<String> =")
                line("    ${limits.summed()}")
                line()
            }
            if (reach.mapHeld(component.fields).isNotEmpty()) {
                line("override fun mapHeld(change: (place: String, item: Item) -> Item): ${component.name} =")
                line("    ${copied(component.fields)}")
                line()
            }
            val kind = if (isObject) "object Address" else "companion object"
            val span = component.span.copy(since = component.span.since ?: shapes.releases.first())
            val availability = "Availability(${span.arguments().removePrefix(", ")})"
            line("$kind : ComponentAddress<${component.name}>(\"${component.key}\", ${component.name}::class.java, $availability)")
        }
        authoring(component.name, component.fields)
    }

    private fun Code.annotated(
        name: String,
        note: String,
        fields: List<Field> = emptyList(),
    ) {
        doc(note, fields)
        line("@TypewriterType(id = \"${typeId(name)}\")")
    }

    /** What a creator reads where they choose this. */
    private fun Code.display(
        note: String,
        icon: String?,
    ) {
        val parts = listOfNotNull(note.ifEmpty { null }?.let { "description = \"$it\"" }, icon?.let { "icon = \"$it\"" })
        if (parts.isNotEmpty()) line("@TypewriterDisplay(${parts.joinToString()})")
    }

    private fun Code.doc(
        note: String,
        fields: List<Field>,
    ) = line("/** ${(listOf(note) + fields.mapNotNull(Field::note)).joinToString(" ")} */")

    private fun Code.dataClass(
        name: String,
        fields: List<Field>,
        parent: String?,
        members: Code.() -> Unit,
    ) {
        val extends = parent?.let { " : $it" }.orEmpty()
        if (fields.isEmpty()) {
            block("data object $name$extends {", "}", members)
        } else {
            block("data class $name(", ")$extends {") {
                for (field in fields) {
                    line("val ${field.name}: ${field.kotlinType()}${field.kotlinDefault()?.let { " = $it" }.orEmpty()},")
                }
            }
            val checks = fields.flatMap { it.checks() }
            block("", "}") {
                if (checks.isNotEmpty()) block("init {") { checks.forEach { line(it) } }
                members()
            }
        }
        line()
    }

    private fun Code.limits(
        name: String,
        inside: Code.() -> Unit,
    ) {
        block("internal fun $name.limits(version: GameVersion): List<String> =", "", inside)
    }

    private fun Code.mapHeld(
        name: String,
        inside: Code.() -> Unit,
    ) {
        block("internal fun $name.mapHeld(change: (String, Item) -> Item): $name =", "", inside)
    }

    /** What a new value starts from, also when a formula leaves these out. */
    private fun Code.authoring(
        name: String,
        fields: List<Field>,
    ) {
        val defaults = fields.filter { it.default != null }
        if (defaults.isEmpty()) return
        block("object ${name}Authoring : Authoring {") {
            block("val rules = ${name}Definition.rules {") {
                for (field in defaults) line("${field.name} { default(${field.startingValue(fields)}) }")
            }
        }
        line()
    }

    /** The default, followed to its value when it is that of another field. */
    private fun Field.startingValue(all: List<Field>): String? = all.find { it.name == default }?.default ?: default
}

private fun List<String>.summed(): String = if (isEmpty()) "emptyList()" else joinToString(" + ")

private const val ONLY_UNTESTED = "init { require(type.key !in TESTED) { \"`\${type.key}` has a test of its own.\" } }"

internal fun String.path(file: String): String = "${replace('.', '/')}/$file.kt"

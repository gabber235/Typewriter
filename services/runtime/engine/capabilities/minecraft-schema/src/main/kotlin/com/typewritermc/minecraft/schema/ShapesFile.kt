package com.typewritermc.minecraft.schema

// Reads the shapes file. Each line says one thing, and a line that says anything unknown is an error.

fun parseShapes(text: String): Shapes {
    val blocks = mutableListOf<Block>()
    text.lineSequence().forEachIndexed { index, line ->
        if (line.isBlank() || line.trimStart().startsWith('#')) return@forEachIndexed
        val read = Line(index + 1, line.trim().tokens())
        if (line.startsWith(' ')) {
            (blocks.lastOrNull() ?: read.fail("belongs to nothing")).inside += read
        } else {
            blocks += Block(read)
        }
    }
    return ShapesReader(blocks).read()
}

private class Block(
    val head: Line,
) {
    val inside = mutableListOf<Line>()
}

private class Line(
    private val number: Int,
    private val words: List<String>,
) {
    private var next = 0

    val kind: String get() = words.first()

    fun word(): String = words.getOrNull(next++) ?: fail("ends too early")

    fun wordOrNull(): String? = words.getOrNull(next)?.also { next++ }

    fun rest(): List<String> = words.drop(next).also { next = words.size }

    fun fail(problem: String): Nothing = error("Line $number $problem: ${words.joinToString(" ")}")
}

/** What can follow the name of anything, in any order. */
private class Extras(
    line: Line,
) {
    private val flags = mutableListOf<String>()
    private var since: Release? = null
    private var before: Release? = null
    var note: String? = null
        private set
    var default: String? = null
        private set
    val deviations = mutableListOf<Deviation>()

    init {
        generateSequence(line::wordOrNull).forEach { word -> read(word, line) }
    }

    val span get() = Span(since, before)

    private fun read(
        word: String,
        line: Line,
    ) {
        when {
            word.startsWith('~') -> deviations += Deviation(word.drop(1).span(), line.word().unquoted(), line.word().unquoted())
            word.startsWith(">=") -> since = Release.parse(word.drop(2))
            word.startsWith('<') -> before = Release.parse(word.drop(1))
            word.startsWith('"') -> note = if (note == null) word.unquoted() else line.fail("has two notes")
            word == "=" -> default = line.word().unquoted()
            else -> flags += word
        }
    }

    fun take(flag: String): Boolean = flags.remove(flag)

    /** The value of a flag written as [start] and then the value. */
    fun takeAfter(start: String): String? = flags.find { it.startsWith(start) }?.also(flags::remove)?.removePrefix(start)

    fun requireAllTaken(line: Line) {
        if (flags.isNotEmpty()) line.fail("says something unknown, ${flags.joinToString()}")
    }
}

private class ShapesReader(
    private val blocks: List<Block>,
) {
    private val shapes = LinkedHashMap<String, Shape>()
    private val keys = LinkedHashMap<String, Key>()
    private val components = mutableListOf<Component>()
    private val unsaved = LinkedHashMap<String, String>()
    private val aliases = LinkedHashMap<String, String>()
    private var releases = emptyList<Release>()

    fun read(): Shapes {
        blocks.forEach(::read)
        return Shapes(releases, components, unsaved, aliases, keys, shapes)
    }

    private fun read(block: Block) {
        val line = block.head
        when (line.word()) {
            "releases" -> releases = line.rest().map(Release::parse)
            "unsaved" -> unsaved[line.word()] = line.word().unquoted()
            "alias" -> aliases[line.word()] = line.word()
            "key" -> add(Key(line.word(), line.word(), added = null))
            "newkey" -> add(newKey(line))
            "component" -> components += component(block)
            else -> addShape(block)
        }
    }

    private fun addShape(block: Block) {
        val line = block.head
        val name = line.word()
        val shape =
            when (line.kind) {
                "choice" -> choice(name, block)
                "record" -> record(name, block)
                "either" -> either(name, block)
                "variants" -> variants(name, block)
                "keyed" -> keyed(name, block)
                "group" -> Group(name, key = line.word(), tag = line.word(), note = line.word().unquoted())
                "collection" -> ListTest(name, element = line.word().type(), note = line.word().unquoted())
                else -> line.fail("is of no known kind")
            }
        if (shapes.put(name, shape) != null) line.fail("is wrong, `$name` is described twice")
    }

    private fun add(key: Key) {
        check(keys.put(key.name, key) == null) { "`${key.name}` is described twice." }
    }

    private fun newKey(line: Line): Key {
        val name = line.word()
        val registry = line.word()
        val words = line.rest()
        val (label, example, note) = words.filter { it.startsWith('"') }.map { it.unquoted() }
        return Key(name, registry, AddedKey(label, example, note, isOpen = "open" in words))
    }

    private fun component(block: Block): Component {
        val line = block.head
        val key = line.word()
        val name = line.word()
        val extras = Extras(line)
        val component =
            Component(
                key = key,
                name = name,
                note = extras.note.orEmpty(),
                icon = extras.takeAfter("icon="),
                span = extras.span,
                isHandwritten = extras.take("hand"),
                isAdapted = extras.take("adapted"),
                oldSwitch = extras.takeAfter("switch")?.let { OldSwitch(it.removePrefix("=").ifEmpty { null }) },
                fields = block.inside.map(::field),
                deviations = extras.deviations,
            )
        extras.requireAllTaken(line)
        if (!component.isHandwritten && component.note.isEmpty()) line.fail("has no note")
        return component
    }

    private fun choice(
        name: String,
        block: Block,
    ): Choice {
        val line = block.head
        val path = line.word()
        val extras = Extras(line)
        val values = block.inside.flatMap(Line::rest).map { it.choiceValue() }
        val choice = Choice(name, extras.note.orEmpty(), path, extras.take("hand"), extras.take("number"), values)
        extras.requireAllTaken(line)
        return choice
    }

    private fun record(
        name: String,
        block: Block,
    ): Record {
        val line = block.head
        val first = line.word()
        val path = first.takeIf { "::" in it }
        val note = if (path == null) first else line.word()
        val wraps = if (line.wordOrNull() == "wraps") line.word().type() else null
        return Record(name, note.unquoted(), path, wraps, block.inside.map(::field))
    }

    private fun either(
        name: String,
        block: Block,
    ) = Either(name, block.head.word().unquoted(), cases(block, hasWire = false))

    private fun variants(
        name: String,
        block: Block,
    ): Variants {
        val line = block.head
        val dispatcher = line.word()
        val path = line.word()
        val extras = Extras(line)
        val variants = Variants(name, extras.note.orEmpty(), path, dispatcher, extras.take("namespaced"), cases(block, hasWire = true))
        extras.requireAllTaken(line)
        return variants
    }

    private fun keyed(
        name: String,
        block: Block,
    ): Keyed {
        val dispatcher = block.head.word()
        val note = block.head.word().unquoted()
        val (known, rest) = cases(block, hasWire = true).partition { it.wire != null }
        return Keyed(name, note, dispatcher, known, rest.singleOrNull() ?: block.head.fail("needs one line for the rest"))
    }

    private fun cases(
        block: Block,
        hasWire: Boolean,
    ): List<Case> {
        val groups = mutableListOf<Pair<Line, MutableList<Line>>>()
        for (line in block.inside) {
            if (line.kind == "case" || line.kind == "rest") groups += line to mutableListOf() else groups.last().second += line
        }
        return groups.map { (line, fields) -> case(line, fields, hasWire && line.kind == "case") }
    }

    private fun case(
        line: Line,
        fields: List<Line>,
        hasWire: Boolean,
    ): Case {
        line.word()
        val name = line.word()
        val wire = if (hasWire) line.word() else null
        val extras = Extras(line)
        val bare =
            extras.takeAfter("bare<")?.split('=')?.let { (before, field) -> Bare(Release.parse(before), field) }
        val icon = extras.takeAfter("icon=")
        extras.requireAllTaken(line)
        return Case(name, wire, extras.note.orEmpty(), extras.span, bare, icon, fields.map(::field))
    }

    private fun field(line: Line): Field {
        val wire = line.word().takeUnless { it == "*" }
        val name = line.word()
        val type = line.word().type()
        val extras = Extras(line)
        val field =
            Field(
                wire = wire,
                name = name,
                type = type,
                span = extras.span,
                isOptional = extras.take("?"),
                default = extras.default,
                isCompact = extras.take("compact"),
                taggedBefore = extras.takeAfter("tagged<")?.let(Release::parse),
                deviations = extras.deviations,
                note = extras.note,
            )
        extras.requireAllTaken(line)
        return field
    }
}

private val CHOICE_VALUE = Regex("(?:([A-Za-z]+)=)?([a-z0-9_]+)((?:<|>=)[0-9.]+)?")

private fun String.choiceValue(): ChoiceValue {
    val (name, wire, span) = checkNotNull(CHOICE_VALUE.matchEntire(this)) { "`$this` is no value of a choice." }.destructured
    return ChoiceValue(name.ifEmpty { wire.pascalCase() }, wire, span.span())
}

private fun String.span(): Span =
    when {
        isEmpty() -> Span()
        startsWith(">=") -> Span(since = Release.parse(drop(2)))
        startsWith('<') -> Span(before = Release.parse(drop(1)))
        else -> error("`$this` is no span of releases.")
    }

private val TYPE = Regex("(\\w+)(?:\\((.*)\\))?(?:\\[(>?)([^.\\]]*(?:\\.\\d+)?)\\.\\.([^\\]]*)])?")

internal fun String.type(): Type {
    val match = checkNotNull(TYPE.matchEntire(this)) { "`$this` is no type." }
    val (name, arguments, above, least, most) = match.destructured
    val range = if (match.groups[LEAST] != null) Range(least.ifEmpty { null }, most.ifEmpty { null }, above.isNotEmpty()) else null
    return Type(name, if (arguments.isEmpty()) emptyList() else arguments.splitOutside(',').map { it.type() }, range)
}

/** The group of [TYPE] that only takes part when the type has a range. */
private const val LEAST = 4

/** The parts between each [separator] that no bracket encloses. */
internal fun String.splitOutside(separator: Char): List<String> {
    val parts = mutableListOf(StringBuilder())
    var depth = 0
    for (character in this) {
        if (character in "([{") depth++
        if (character in ")]}") depth--
        if (character == separator && depth == 0) parts += StringBuilder() else parts.last().append(character)
    }
    return parts.map { it.toString() }
}

private val WORD = Regex("\"[^\"]*\"|`[^`]*`|[^\\s\"`]+")

private fun String.tokens(): List<String> = WORD.findAll(this).map { it.value }.toList()

private fun String.unquoted(): String {
    check(length >= 2 && first() == last() && first() in "\"`") { "`$this` has to stand in quotes." }
    return drop(1).dropLast(1)
}

internal fun String.pascalCase(): String = split('_', '/').joinToString("") { part -> part.replaceFirstChar(Char::uppercase) }

package com.typewritermc.minecraft.schema

/** Writes how Paper reads and writes what [RecordWriter] made types for, in the form the newest release saves. */
internal class AdapterWriter(
    private val shapes: Shapes,
) {
    fun files(): Map<String, String> =
        mapOf(
            PAPER_PACKAGE.path("GameItemCodecs") to
                sourceFile(PAPER_PACKAGE, shapes.importable() - "default") {
                    shapes.records().forEach { shape(it) }
                    components()
                },
        )

    private fun Code.components() {
        val written = shapes.components.filterNot { it.isHandwritten || it.isAdapted }
        written.filter { it.fields.isNotEmpty() && it.fields.whole == null }.forEach { codec(it.name, it.name, it.fields) }
        line("/** The components of the game that need no adapter written by hand. */")
        block("internal val GAME_COMPONENTS: List<ComponentAdapter<*>> =", "") {
            block("listOf(", ")") { written.forEach { line("${adapter(it)},") } }
        }
    }

    private fun adapter(component: Component): String {
        val name = component.name
        val whole = component.fields.whole
        return when {
            component.fields.isEmpty() -> "marker($name.Address, $name)"
            whole == null -> "component($name, ${name}Codec)"
            else -> "component($name, ${codec(whole)}, ::$name) { it.${whole.name} }"
        }
    }

    private fun Code.shape(shape: Shape) {
        when (shape) {
            is Choice -> if (!shape.isHandwritten) choice(shape)
            is Group -> group(shape)
            is Record -> record(shape)
            is Either -> either(shape)
            is Variants -> variants(shape)
            is Keyed -> keyed(shape)
            is ListTest -> error("`${shape.name}` was not written out.")
        }
    }

    private fun Code.choice(choice: Choice) {
        val numbered = if (choice.isNumbered) ", isNumbered = true" else ""
        block("internal object ${choice.name}Codec : ChoiceCodec<${choice.name}>(listOf(", ")$numbered)") {
            for (value in choice.values) line("SavedChoice(\"${value.wire}\", ${choice.name}.${value.name}${value.span.arguments()}),")
        }
        line()
    }

    private fun Code.group(group: Group) {
        val name = group.name
        block("internal object ${name}Codec : GroupCodec<$name>() {") {
            line("override fun tagged(tag: String) = $name.Tagged(${group.tag}.of(tag))")
            line("override fun listed(keys: List<String>) = $name.Listed(keys.map(${group.key}::of))")
            block("override fun name(value: $name) = when (value) {") {
                line("is $name.Tagged -> GroupName.Tag(value.tag.key)")
                line("is $name.Listed -> GroupName.Keys(value.keys.map { it.key })")
            }
        }
        line()
    }

    private fun Code.record(record: Record) {
        if (record.wraps == null) return codec(record.name, record.name, record.fields)
        val whole = record.fields.first()
        codec(record.name, record.name, record.fields, base = "BareOrRecordCodec<${record.name}>(\"${whole.wire}\")") {
            line("override fun bare(tag: Nbt, tags: ItemTags) = ${record.name}(${whole.name} = ${codec(whole)}.read(tag, tags))")
        }
    }

    private fun Code.caseCodecs(
        shape: Shape,
        cases: List<Case>,
    ) = cases
        .filter { it.fields.isNotEmpty() && it.fields.whole == null }
        .forEach { codec(shape.name + it.name, "${shape.name}.${it.name}", it.fields) }

    /** The value a case reads from the whole tag. */
    private fun readWhole(
        shape: Shape,
        case: Case,
    ): String {
        val whole = case.fields.whole ?: return "${shape.name}${case.name}Codec.read(tag, tags)"
        return "${shape.name}.${case.name}(${codec(whole)}.read(tag, tags))"
    }

    private fun writeWhole(
        shape: Shape,
        case: Case,
    ): String {
        val whole = case.fields.whole ?: return "${shape.name}${case.name}Codec.write(value, tags)"
        return "${codec(whole)}.write(value.${whole.name}, tags)"
    }

    private fun Code.either(either: Either) {
        caseCodecs(either, either.cases)
        val (named, other) = either.cases.partition { case -> case.fields.whole?.let { it.type.isText() } == true }
        check(named.size == 1 && other.size == 1) { "Paper tells the cases of `${either.name}` apart by one being text and one not." }
        block("internal object ${either.name}Codec : TagCodec<${either.name}>() {") {
            line("override fun read(tag: Nbt, tags: ItemTags): ${either.name} =")
            line("    if (tag is Nbt.Text) ${readWhole(either, named.single())} else ${readWhole(either, other.single())}")
            block("override fun write(value: ${either.name}, tags: ItemTags): Nbt = when (value) {") {
                either.cases.forEach { line("is ${either.name}.${it.name} -> ${writeWhole(either, it)}") }
            }
        }
        line()
    }

    private fun Type.isText(): Boolean = name == "text" || name == "id" || name in shapes.keys

    private fun Code.variants(variants: Variants) {
        val name = variants.name
        caseCodecs(variants, variants.cases)
        val prefix = if (variants.isNamespaced) "minecraft:" else ""
        block("internal object ${name}Codec : RecordCodec<$name>() {") {
            block("override fun FieldReader.read(): $name = when (val type = required(\"type\", StringCodec)) {") {
                for (case in variants.cases) {
                    val value = if (case.fields.isEmpty()) "$name.${case.name}" else "$name${case.name}Codec.readFields(this)"
                    line("\"$prefix${case.wire}\" -> $value")
                }
                line("else -> refuse(\"Typewriter cannot keep the kind `\$type`.\")")
            }
            block("override fun FieldWriter.write(value: $name) = when (value) {") {
                for (case in variants.cases) {
                    val fields = if (case.fields.isEmpty()) "" else "; $name${case.name}Codec.writeFields(this, value)"
                    line("is $name.${case.name} -> { put(\"type\", StringCodec, \"$prefix${case.wire}\")$fields }")
                }
            }
        }
        line()
    }

    private fun Code.keyed(keyed: Keyed) {
        val name = keyed.name
        val rest = "$name.${keyed.rest.name}"
        caseCodecs(keyed, keyed.cases)
        block("internal object ${name}Codec : KeyedCodec<$name>() {") {
            block("override fun read(key: String, tag: Nbt, tags: ItemTags): $name = when (key) {") {
                for (case in keyed.cases) {
                    val value = case.unlessBare(readWhole(keyed, case)) { field -> readBare(keyed, case, field) }
                    line("\"minecraft:${case.wire}\" -> $value")
                }
                line("else -> tag.fields { $rest(${checkNotNull(keyed.rest.fields.whole).type.name}.of(key)) }")
            }
            block("override fun key(value: $name): String = when (value) {") {
                keyed.cases.forEach { line("is $name.${it.name} -> \"minecraft:${it.wire}\"") }
                line("is $rest -> value.type.key")
            }
            block("override fun write(value: $name, tags: ItemTags): Nbt = when (value) {") {
                keyed.cases.forEach { line("is $name.${it.name} -> ${it.unlessBare(writeWhole(keyed, it), ::writeBare)}") }
                line("is $rest -> compound()")
            }
        }
        line()
    }

    private fun Case.unlessBare(
        whole: String,
        alone: (Field) -> String,
    ): String {
        if (bare == null) return whole
        val field = fields.first { it.name == bare.field }
        return "if (tags.version < ${bare.before.kotlin()}) ${alone(field)} else $whole"
    }

    private fun readBare(
        shape: Shape,
        case: Case,
        field: Field,
    ): String = "${shape.name}.${case.name}(${field.name} = ${codec(field)}.read(tag, tags))"

    private fun writeBare(field: Field): String =
        "${codec(field)}.write(value.${field.name} ?: refuse(\"This needs ${field.name.words()}.\"), tags)"

    private fun Code.codec(
        codecName: String,
        type: String,
        fields: List<Field>,
        base: String = "RecordCodec<$type>()",
        members: Code.() -> Unit = {},
    ) {
        block("internal object ${codecName}Codec : $base {") {
            block("override fun FieldReader.read(): $type {") {
                fields.forEach { line("val ${it.name} = ${reading(it)}") }
                line("return $type(${fields.joinToString { "${it.name} = ${it.name}" }})")
            }
            block("override fun FieldWriter.write(value: $type) {") {
                for (field in fields) {
                    val put = if (field.isNullable) "putIfSet" else "put"
                    line("$put(\"${field.wire}\", ${codec(field)}, value.${field.name}${field.span.arguments()})")
                }
            }
            members()
        }
        line()
    }

    private fun reading(field: Field): String {
        val arguments = "(\"${field.wire}\", ${codec(field)})"
        return when {
            field.isNullable -> "optional$arguments"
            field.default != null -> "optional$arguments { ${field.default} }"
            else -> "required$arguments"
        }
    }

    private fun codec(field: Field): String =
        if (field.isCompact) "ListCodec(${codec(field.type.arguments.single())}, isCompact = true)" else codec(field.type)

    private fun codec(type: Type): String =
        when (type.name) {
            "list" -> "ListCodec(${codec(type.arguments.single())})"
            "map" -> "MapCodec(${type.arguments.joinToString { codec(it) }})"
            "bounds" -> if (type.isDecimal()) "DecimalRangeCodec" else "WholeRangeCodec"
            "payload" -> "${type.payload()}Codec"
            "id" -> "KeyCodec(NamespacedKey) { it.key }"
            in shapes.keys -> "KeyCodec(${type.name}) { it.key }"
            else -> PLAIN_CODECS[type.name] ?: "${type.name}Codec"
        }

    private companion object {
        val PLAIN_CODECS =
            mapOf(
                "flag" to "FlagCodec",
                "int" to "WholeCodec",
                "ubyte" to "UnsignedByteCodec",
                "long" to "LongCodec",
                "float" to "DecimalCodec",
                "double" to "DoubleCodec",
                "text" to "StringCodec",
                "seconds" to "SecondsCodec",
                "ticks" to "TicksCodec",
                "endless" to "EndlessCodec",
                "rgb" to "ColorCodec",
                "richtext" to "RichTextCodec",
                "item" to "ItemCodec",
                "tags" to "DataCodec",
                "account" to "AccountCodec",
                "block" to "BlockLocationCodec",
                "components" to "ComponentsCodec",
                "tests" to "TestsCodec",
            )
    }
}

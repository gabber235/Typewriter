package com.typewritermc.minecraft.schema

// The shapes a reviewer wrote down, as the shapes file has them.

/** The type of a field, such as `list(StatusEffect)[..256]`. */
data class Type(
    val name: String,
    val arguments: List<Type> = emptyList(),
    val range: Range? = null,
)

/** The numbers or sizes a type allows. [above] leaves out [least] itself. */
data class Range(
    val least: String?,
    val most: String?,
    val above: Boolean,
) {
    override fun toString(): String = "@${if (above) ">" else ""}${least.orEmpty()}..${most.orEmpty()}"
}

/** Where the pinned schema says [signature] instead of what the shapes file says, and why the file is right. */
data class Deviation(
    val span: Span,
    val signature: String,
    val reason: String,
)

/** One field of a compound, or the whole value when [wire] is null. */
data class Field(
    val wire: String?,
    val name: String,
    val type: Type,
    val span: Span,
    val isOptional: Boolean,
    /** The Kotlin value that stands for leaving the field out. */
    val default: String?,
    val isCompact: Boolean,
    /** The release that let this group list its members instead of naming a tag. */
    val taggedBefore: Release?,
    val deviations: List<Deviation>,
    val note: String?,
) {
    /** Whether the game always has it, but only in some releases, so on another release it has no value. */
    val isNeededInSpan: Boolean get() = !isOptional && default == null && !span.isAlways

    val isNullable: Boolean get() = isOptional || isNeededInSpan
}

/** Something with a name in Kotlin that fields can have as their type. */
sealed interface Shape {
    val name: String
    val note: String
}

data class Choice(
    override val name: String,
    override val note: String,
    val path: String,
    val isHandwritten: Boolean,
    val isNumbered: Boolean,
    val values: List<ChoiceValue>,
) : Shape

/** One value of a choice under the name one span of releases saves it as. */
data class ChoiceValue(
    val name: String,
    val wire: String,
    val span: Span,
)

data class Record(
    override val name: String,
    override val note: String,
    val path: String?,
    /** What the game also reads in place of the whole record, for its first field alone. */
    val wraps: Type?,
    val fields: List<Field>,
) : Shape

/** One of several forms the game tells apart by what kind of tag it finds. */
data class Either(
    override val name: String,
    override val note: String,
    val cases: List<Case>,
) : Shape

/** One of several records with a `type` field that says which. */
data class Variants(
    override val name: String,
    override val note: String,
    val path: String,
    val dispatcher: String,
    val isNamespaced: Boolean,
    val cases: List<Case>,
) : Shape

/** One entry of a compound whose key says what its value is. [rest] stands for every other component type. */
data class Keyed(
    override val name: String,
    override val note: String,
    val dispatcher: String,
    val cases: List<Case>,
    val rest: Case,
) : Shape

data class Case(
    val name: String,
    val wire: String?,
    val note: String,
    val span: Span,
    val bare: Bare?,
    val icon: String?,
    val fields: List<Field>,
)

/** Before [before] the game saved only the field [field], without the compound around it. */
data class Bare(
    val before: Release,
    val field: String,
)

/** Some keys of one registry: a tag, or each of them. */
data class Group(
    override val name: String,
    override val note: String,
    val key: String,
    val tag: String,
) : Shape

/** What the game asks of a list as a whole. */
data class ListTest(
    override val name: String,
    override val note: String,
    val element: Type,
) : Shape

/** A kind of key by its registry. [added] says what to generate, and is null for one written by hand. */
data class Key(
    val name: String,
    val registry: String,
    val added: AddedKey?,
) {
    val isTag: Boolean get() = registry.startsWith('#')
}

data class AddedKey(
    val label: String,
    val example: String,
    val note: String,
    val isOpen: Boolean,
)

data class Component(
    val key: String,
    val name: String,
    val note: String,
    val icon: String?,
    val span: Span,
    val isHandwritten: Boolean,
    /** Whether only its adapter is written by hand. */
    val isAdapted: Boolean,
    val oldSwitch: OldSwitch?,
    val fields: List<Field>,
    val deviations: List<Deviation>,
)

/** Until 1.21.5 the component said itself whether its lines show, beside [field] or beside its own fields. */
data class OldSwitch(
    val field: String?,
)

data class Shapes(
    val releases: List<Release>,
    val components: List<Component>,
    /** The components items never hold, with the reason. */
    val unsaved: Map<String, String>,
    val aliases: Map<String, String>,
    val keys: Map<String, Key>,
    val shapes: Map<String, Shape>,
) {
    /** The shapes the schema names itself, by their path there. */
    val byPath: Map<String, Shape> =
        shapes.values.mapNotNull { shape -> shape.path()?.let { it to shape } }.toMap()

    private fun Shape.path(): String? =
        when (this) {
            is Choice -> path
            is Record -> path
            is Variants -> path
            else -> null
        }
}

/** The only field when it is the whole value. */
val List<Field>.whole: Field? get() = singleOrNull()?.takeIf { it.wire == null }

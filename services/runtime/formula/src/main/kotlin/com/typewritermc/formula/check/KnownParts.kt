package com.typewritermc.formula.check

import com.typewritermc.stored.OF_USE
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.TypeUse

// What a condition found out about the values it read, for what is only worked out once it is met: after `killer != null`
// there is a killer, and after `payment is Money` it is money.

/** A value that stays what it is while a formula runs: what [root] gives, or a field of it, reached through [fields]. */
data class ReadPart(
    val root: Root,
    val fields: List<String> = emptyList(),
) {
    /** The names something bound or gave that this reads. A level that binds one anew gives it another meaning. */
    internal val names: Set<String>
        get() =
            when (root) {
                is Root.Given -> setOf(root.name)
                is Root.Kept -> root.keys.values.flatMapTo(hashSetOf()) { it.names }
            }

    /** What this keeps in its field [name]. */
    internal fun below(name: String) = copy(fields = fields + name)

    sealed interface Root {
        /** What is bound in the formula or given to it as [name]. */
        data class Given(
            val name: String,
        ) : Root

        /** What the resource [id] keeps for [keys], or the value of it that is [asked] for. */
        data class Kept(
            val id: ResourceId,
            val keys: Map<String, ReadPart>,
            val asked: ReadAs?,
        ) : Root
    }

    companion object {
        /** What is bound or given as [name]. */
        fun given(name: String) = ReadPart(Root.Given(name))
    }
}

/**
 * The part [read] reads, or null when it works something out or can be something else a moment later: a field of what a
 * reference points at, and whatever these changes can change on the way.
 */
internal fun Checker.partOf(read: CheckedExpression): ReadPart? =
    when (read) {
        is LocalRead -> {
            ReadPart.given(read.name)
        }

        is FieldRead -> {
            val followed = schema(read.target.type.nonNull())?.representation is ResolvedRepresentation.LinkWrapper
            if (followed) null else partOf(read.target)?.below(read.field)
        }

        is ThingRead -> {
            // A change can write the field of any thing, whatever that thing is called there.
            if (!read.isKey &&
                writable != null
            ) {
                null
            } else {
                partOf(read.target)?.below(listOfNotNull(read.name, read.asked?.word).joinToString("."))
            }
        }

        is ResourceRead -> {
            val keys = (read.keys + listOfNotNull(read.use).associateBy { OF_USE }).mapValues { (_, key) -> partOf(key) }
            val known = keys.filterValues { it != null }.mapValues { (_, key) -> checkNotNull(key) }
            if (known.size < keys.size || canChange(read.id)) null else ReadPart(ReadPart.Root.Kept(read.id, known, read.asked))
        }

        else -> {
            null
        }
    }

/** The type of each part [condition] tells one of when it [holds], or when it does not. */
internal fun Checker.knownWhen(
    condition: CheckedExpression,
    holds: Boolean = true,
): Map<ReadPart, TypeUse> =
    condition
        .split(holds)
        .mapNotNull { fact -> fact.told() }
        .filter { (_, type) -> type != ERROR }
        .mapNotNull { (value, type) -> partOf(value)?.to(type) }
        .toMap()

/** The value this tells the type of while it holds, with that type. */
private fun CheckedExpression.told(holds: Boolean = true): Pair<CheckedExpression, TypeUse>? =
    when (this) {
        is Not -> value.told(!holds)
        is TypeTest -> if (holds != negated) value to tested else null
        is Equals -> if (holds == negated) besideNull()?.let { it to it.type.nonNull() } else null
        else -> null
    }

private fun Equals.besideNull(): CheckedExpression? =
    when {
        right.isNullWritten -> left
        left.isNullWritten -> right
        else -> null
    }

private val CheckedExpression.isNullWritten: Boolean get() = this is Constant && value == null

/** [read] as what is known about it in [scope]. */
internal fun Checker.asKnown(
    read: CheckedExpression,
    scope: Scope,
): CheckedExpression {
    val type = partOf(read)?.let(scope::known) ?: return read
    return when (read) {
        is LocalRead -> read.copy(type = type)
        is FieldRead -> read.copy(type = type)
        is ThingRead -> read.copy(type = type)
        is ResourceRead -> read.copy(type = type)
        else -> read
    }
}

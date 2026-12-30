package com.typewritermc.formula.execution

import com.typewritermc.identity.Thing
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Mentions
import com.typewritermc.stored.Place
import com.typewritermc.stored.SavedRows
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredDefinition
import com.typewritermc.stored.StoredWrite
import com.typewritermc.stored.ThingTransaction
import com.typewritermc.stored.WriteEvaluation
import com.typewritermc.stored.WriteRun
import com.typewritermc.stored.mentionsOnEnd
import com.typewritermc.types.use
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue

/**
 * A prediction and a realm decision share address resolution, value conversion and change execution. When a change ends a
 * thing, [mentioning] gives the rows it has to empty of it.
 */
fun StoredCodec.ledger(
    execution: ExecutionValues?,
    run: WriteRun,
    stored: RowReader,
    accept: ThingTransaction.(List<StoredWrite>) -> Unit = { writes -> execution?.accept(this, writes) },
    mentioning: (DataValue) -> Collection<StoredPlace> = { emptyList() },
): WriteEvaluation =
    WriteEvaluation(
        saved = DecodedRows(this, execution, stored),
        run = run,
        mentions = StoredMentions(this, execution, mentioning),
        apply = { operation -> checkNotNull(execution).apply(this, operation) },
        accept = accept,
    )

/**
 * The requirements that do not hold for [writes], in the order a creator sees them, where [stored] already has what those
 * leave. Fails when they cannot be judged.
 */
fun StoredCodec.broken(
    execution: ExecutionValues,
    run: WriteRun,
    stored: RowReader,
    writes: List<StoredWrite>,
): List<BrokenRequirement> {
    val broken = mutableListOf<BrokenRequirement>()
    val nothing =
        object : GuardedWrite {
            override fun GuardedTransaction.run() = Unit
        }
    val judged = ledger(execution, run, stored, accept = { execution.judge(this, writes, broken::add) }).evaluate(nothing)
    judged.refusal?.let { error(it.message) }
    return broken
}

/** The thing whose fields the row at [place] holds, as whatever points to it stores it. */
fun StoredCodec.thingAt(place: Place): DataValue = encode(place.thing())

private class DecodedRows(
    private val codec: StoredCodec,
    private val execution: ExecutionValues?,
    private val stored: RowReader,
) : SavedRows {
    override fun at(place: Place): Any? = stored.row(codec.wire(place))?.let { codec.decodeRow(execution, place, it) }

    override fun within(
        within: Place,
        holding: DataValue?,
    ): Map<Place, Any?> =
        stored.rows(codec.wire(within).copy(holding = holding)).entries.associate { (at, row) ->
            val place = codec.place(at)
            place to codec.decodeRow(execution, place, row)
        }

    override fun placeOf(place: Place): Place = execution?.savedAt(place) ?: place
}

private class StoredMentions(
    private val codec: StoredCodec,
    private val execution: ExecutionValues?,
    private val mentioning: (DataValue) -> Collection<StoredPlace>,
) : Mentions {
    override fun of(thing: Thing<*>): Collection<Place> = mentioning(codec.encode(thing)).map(codec::place)

    override fun without(
        thing: Thing<*>,
        place: Place,
        value: Any,
    ): Any? {
        val row = codec.encodeRow(execution, place, value)
        val mentions = codec.mentions(execution, place, row)
        if (mentions.isEmpty()) return value
        return row.without(mentions, codec.encode(thing).mentionsOnEnd())?.let { codec.decodeRow(execution, place, it) }
    }
}

fun StoredCodec.encodeRow(
    execution: ExecutionValues?,
    place: Place,
    value: Any,
): DataValue =
    when (val declaration = place.declaration) {
        is Declaration.Content -> checkNotNull(execution).encode(declaration, value)
        else -> encode(value as Stored)
    }

fun StoredCodec.decodeRow(
    execution: ExecutionValues?,
    place: Place,
    row: DataValue,
): Any? =
    when (val declaration = place.declaration) {
        is Declaration.Content -> checkNotNull(execution).decode(declaration, row)
        else -> record(row)
    }

/** What [row] at [place] points to, and what of it goes when that ends. */
fun StoredCodec.mentions(
    execution: ExecutionValues?,
    place: Place,
    row: DataValue,
): List<Mention> =
    buildList {
        val search = MentionSearch(this@mentions, this)
        when (val declaration = place.declaration) {
            is Declaration.Content -> checkNotNull(execution).mentions(declaration, row, search)
            else -> search.row(StoredDefinition.id.use(), row)
        }
    }

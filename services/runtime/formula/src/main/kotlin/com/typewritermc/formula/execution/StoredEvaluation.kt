package com.typewritermc.formula.execution

import com.typewritermc.identity.Thing
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Mentions
import com.typewritermc.stored.Place
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredDefinition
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
    mentioning: (DataValue) -> Collection<StoredPlace> = { emptyList() },
): WriteEvaluation =
    WriteEvaluation(
        load = { place -> stored.row(wire(place))?.let { decodeRow(execution, place, it) } },
        run = run,
        list = { within, holding ->
            stored.rows(wire(within).copy(holding = holding)).entries.associate { (at, row) ->
                val place = place(at)
                place to decodeRow(execution, place, row)
            }
        },
        mentions = StoredMentions(this, execution, mentioning),
        apply = { operation -> checkNotNull(execution).apply(this, operation) },
        accept = { writes -> execution?.accept(this, writes) },
    )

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

package com.typewritermc.engine.values.testing

import com.typewritermc.formula.execution.RowReader
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue

/** What a test keeps as stored [rows]. A query gives every row of its declaration, as a reader may. */
class TestRows(
    private val rows: Map<StoredPlace, DataValue> = emptyMap(),
) : RowReader {
    override fun row(place: StoredPlace): DataValue? = rows[place]

    override fun rows(query: StoredPlace): Map<StoredPlace, DataValue> = rows.filterKeys { it.declaration == query.declaration }
}

package com.typewritermc.formula.execution

import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue

/** Where a run reads what is stored. */
interface RowReader {
    /** What is stored at [place], or null when nothing is. */
    fun row(place: StoredPlace): DataValue?

    /** Every row [query] asks for. */
    fun rows(query: StoredPlace): Map<StoredPlace, DataValue>
}

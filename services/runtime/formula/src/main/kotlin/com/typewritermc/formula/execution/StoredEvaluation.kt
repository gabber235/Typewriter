package com.typewritermc.formula.execution

import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Place
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteEvaluation
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import java.time.Instant

/** A prediction and a realm decision share address resolution, value conversion and change execution. */
fun StoredCodec.ledger(
    execution: ExecutionValues?,
    now: Instant,
    read: (StoredPlace) -> DataValue?,
): WriteEvaluation =
    WriteEvaluation(
        load = { place ->
            read(wire(place))?.let { data ->
                when (val declaration = place.declaration) {
                    is Declaration.Content -> checkNotNull(execution).decode(declaration, data)
                    else -> record(data)
                }
            }
        },
        now = now,
        apply = { operation -> checkNotNull(execution).apply(this, operation) },
        accept = { write -> execution?.accept(this, write) },
    )

fun StoredCodec.encodeRow(
    execution: ExecutionValues?,
    place: Place,
    value: Any,
): DataValue =
    when (val declaration = place.declaration) {
        is Declaration.Content -> checkNotNull(execution).encode(declaration, value)
        else -> encode(value as Stored)
    }

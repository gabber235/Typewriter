package com.typewritermc.formula.execution

import com.typewritermc.identity.InstancePath
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.typed_value.PortableValue

/** Typed portable values preserve scalar widths and generic arguments across saved evaluations. */
data class ExecutionFieldEvidence(
    val at: ValueLocation,
    val inputs: Map<String, PortableValue>,
    val answer: PortableValue?,
    val path: InstancePath = InstancePath(),
)

data class ObservedField(
    val value: Any?,
    val evidence: ExecutionFieldEvidence,
)

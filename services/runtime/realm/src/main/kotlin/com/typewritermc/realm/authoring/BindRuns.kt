package com.typewritermc.realm.authoring

import com.typewritermc.authoring.AuthoredReads
import com.typewritermc.discovery.runExtension
import com.typewritermc.formula.BindBuilder
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.realm.catalog.code
import com.typewritermc.types.Ref
import com.typewritermc.types.catalog.DerivedFailure
import com.typewritermc.types.catalog.DerivedTarget
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.toSkir
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldDefault
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What the bind registered for [owner]'s type parameter [key] computes from [owner]'s content, run on this reader. The
 * bind reads [owner] through the type its creator's choices give, so it never needs the type it computes; reading that
 * type anyway, here or through another resource, is a loop, which the query graph answers through [DerivedTypeOf.onCycle];
 * a reader outside the graph takes the answer from its view's graph ([ObservationRecorder.answer]).
 */
internal fun CapturedAuthoringReads.boundType(
    owner: ResourceId,
    key: String,
): DerivedTarget {
    val definition = record(owner)?.configuration?.definition ?: return DerivedTarget.Missing(DerivedFailure.NoBlock)
    val binds =
        original.catalog.code.extensions.binds
            .filter { it.key.owner == definition && it.key.name == key }
    val bind =
        when (binds.size) {
            0 -> return DerivedTarget.Missing(DerivedFailure.NoBlock)
            1 -> binds.single()
            else -> return DerivedTarget.Missing(DerivedFailure.Conflict(binds.map { it.origin }))
        }
    val binding =
        authoredBinding(owner)
            ?: return DerivedTarget.Missing(DerivedFailure.Failed(bind.origin, "The resource's own type does not resolve."))
    val record = BoundRecord(this, TypeDefinitionId.derived(owner, key))
    return runExtension({
        bind.run(record, binding)
        record.target()
    }) { failure -> DerivedTarget.Missing(DerivedFailure.Failed(bind.origin, failure.message ?: failure::class.simpleName.orEmpty())) }
}

/**
 * What a bind computes, kept in the query graph: an edit reruns only the binds whose reads it changed. A bind that needs
 * its own result, through any chain of binds, answers a loop through every owner on it.
 */
internal data class DerivedTypeOf(
    val owner: ResourceId,
    val key: String,
) : RealmQuery<DerivedTarget> {
    context(reads: RealmReads)
    override fun compute(): DerivedTarget = tracked().boundType(owner, key)

    /** Sorted, so the answer is equal whichever member a pass entered first, and readers keep early cutoff. */
    override fun onCycle(members: Set<GraphKey<*>>): DerivedTarget =
        DerivedTarget.Missing(
            DerivedFailure.Loop(
                members
                    .filterIsInstance<DerivedTypeOf>()
                    .map { it.owner }
                    .distinct()
                    .sortedBy { it.value },
            ),
        )
}

/**
 * The type one bind computes, kept apart until the bind finishes, so a bind that fails adds nothing: the record its fields
 * declare, or the type it answers, which the derived id then aliases.
 */
private class BoundRecord(
    private val reads: CapturedAuthoringReads,
    private val id: TypeDefinitionId,
) : BindBuilder,
    AuthoredReads by reads {
    private val fields = mutableListOf<FieldDeclaration>()
    private var answered: TypeUse? = null

    override fun field(
        name: String,
        type: TypeUse,
        fallback: DataValue?,
    ) {
        check(answered == null) { "A bind that answers a type declares no fields, but this one declared field $name after answering." }
        val owner = FieldOwner(definition = id, name = name)
        fields +=
            FieldDeclaration.partial(
                owner = owner,
                type = type.toTemplate(),
                fallback = fallback?.let { FieldDefault(owner = owner, value = it) },
            )
    }

    override fun answer(type: TypeUse) {
        check(answered == null) { "A bind answers one type, but this one answered twice." }
        check(fields.isEmpty()) { "A bind that answers a type declares no fields, but this one answered after declaring fields." }
        answered = type
    }

    override fun Ref<*, *>.typeArgument(index: Int): TypeUse {
        val arguments = reads.typeArguments(target.toSkir()) ?: error("The linked resource is gone or its type does not resolve.")
        check(index in arguments.indices) { "The linked resource's type has no argument $index." }
        return checkNotNull(arguments[index]) { "The linked resource's creator has not chosen its argument $index yet." }
    }

    override fun Ref<*, *>.typeBeside(name: String): TypeUse {
        checkNotNull(reads.typeArguments(target.toSkir())) { "The linked resource is gone or its type does not resolve." }
        return TypeDefinitionId.derived(target.toSkir(), name).use()
    }

    /** What the derived id leads to: the answered type, or the declared record. */
    fun target(): DerivedTarget =
        answered?.let(DerivedTarget::Plain)
            ?: DerivedTarget.Declared(
                TypeDefinition.partial(
                    id = id,
                    representation = RepresentationTemplate.createRecord(fields = fields.toList(), form = RecordForm.CONCRETE),
                ),
            )
}

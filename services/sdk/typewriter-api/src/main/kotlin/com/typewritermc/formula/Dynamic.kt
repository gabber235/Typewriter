package com.typewritermc.formula

import com.typewritermc.authoring.AuthoredReads
import com.typewritermc.authoring.BoundPath
import com.typewritermc.authoring.FieldPath
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.checking.DraftType
import com.typewritermc.dsl.TypewriterDsl
import com.typewritermc.types.Ref
import com.typewritermc.types.catalog.BindKey
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId

/**
 * Says what content means: which names the formulas of a resource can see, what others get when they name it, and
 * which type parameters its content computes. Registration runs once when the extension loads, on the realm and on
 * every engine; only the registered blocks read content. Hooks register per draft type, as realm checks do, so a hook
 * on a parent contract also runs for its subtypes in other artifacts. A provider object carries
 * `@TypewriterDynamicProvider`, and codegen emits its adapter.
 */
interface DynamicProvider {
    fun Dynamics.register()
}

@TypewriterDsl
interface Dynamics {
    /** A hook for every resource that [type] matches, reading it through its draft. */
    fun <D> each(
        type: DraftType<D>,
        dynamic: DynamicBuilder.(D) -> Unit,
    )

    /**
     * A hook for every resource of [definition], whatever its type arguments, such as any `Definition<T>`. It matches
     * by definition alone, as a draft type's match does, so it reads no type argument.
     */
    fun each(
        definition: TypeDefinitionId,
        dynamic: DynamicBuilder.(ResourceId) -> Unit,
    )

    /**
     * Computes [parameter] from the content of each resource of exactly its type, read through the draft the handle
     * carries. Registering it makes the parameter computed, so a creator never chooses it; a parameter without a bind
     * stays creator chosen. Only the artifact that declares the type may bind it.
     */
    fun <D> bind(
        parameter: BindParameter<D>,
        bind: BindBuilder.(D) -> Unit,
    )
}

/**
 * A type parameter of a resource type that a bind may compute, with the draft its bind block reads. Codegen emits one
 * per type parameter in `XBind`. The draft reads every field whose type holds a type parameter as unavailable, so a bind
 * computes from concrete content alone.
 */
class BindParameter<D>
    @GeneratedSdkApi
    constructor(
        val key: BindKey,
        internal val draft: DraftType<D>,
    )

/**
 * The type one bind block computes for one resource: a record it declares field by field, or a type it answers whole.
 * It reads authored content through its own receiver. A block either declares fields or answers once; doing both, or
 * answering twice, fails the bind.
 */
@TypewriterDsl
interface BindBuilder : AuthoredReads {
    /** A field of [type]. An omitted field uses [fallback] when supplied. */
    fun field(
        name: String,
        type: TypeUse,
        fallback: DataValue? = null,
    )

    /**
     * The computed parameter means [type], built from what the bind reads, such as [typeArgument] of a linked resource.
     * The computed type follows [type] wherever it leads, so a change there changes it without running this bind again.
     */
    fun answer(type: TypeUse)

    /**
     * The type argument at [index] of the resource this link names, as its creator chose it or as its own bind computes
     * it: a computed argument is that resource's computed type, whatever its bind makes of it later. Fails the bind
     * when the resource is gone, its type does not resolve, or its creator has not chosen that argument yet.
     */
    fun Ref<*, *>.typeArgument(index: Int): TypeUse
}

/** What one hook says about one resource. It reads authored content through its own receiver. */
@TypewriterDsl
interface DynamicBuilder : AuthoredReads {
    /**
     * Declares a writable export with the key type of the first resource argument. [requirements] is a field holding
     * the list of [com.typewritermc.stored.Requirement] every written value must meet.
     */
    fun stored(
        default: FieldPath,
        requirements: FieldPath? = null,
    )

    /** What the formulas of one own field can see. It wins over every container's contents. */
    fun scope(
        field: FieldPath,
        block: ScopeBuilder.() -> Unit,
    )

    /** What the formulas of this resource's contents can see. */
    fun scopeContents(block: ScopeBuilder.() -> Unit)

    /** What others get when they name this resource. Without exports, naming it gives a reference to it. */
    fun exports(block: ExportBuilder.() -> Unit)
}

/**
 * What one item of a list says on the level its [ScopeBuilder.each] runs for. It has no `each` of its own: a level
 * iterates one list deep, and a list that is another resource's contents joins through [include].
 */
@TypewriterDsl
interface ItemScopeBuilder : AuthoredReads {
    /** [name] means the resource [id], so a formula naming it can hold a reference to it. */
    fun resource(
        name: String,
        id: ResourceId,
    )

    /**
     * This level also holds every name the contents level of [owner] holds, such as a book holding the names of each
     * of its pages. Names a level holds directly and names it includes are one level: the same name twice is an
     * ambiguity, wherever each came from.
     */
    fun include(owner: ResourceId)
}

/** One level of names. Two resources under one name on one level are an ambiguity where a formula uses that name. */
@TypewriterDsl
interface ScopeBuilder : ItemScopeBuilder {
    /**
     * Runs [block] for each item of [list] on its own, with the item's value, so adding, removing or changing one item
     * runs only that item's block again, and an item whose value is unavailable says nothing. Over a list of the
     * resource the hook runs for, an item's block runs apart from the rest of the hook; over another resource's list,
     * every block runs whenever the hook does.
     */
    fun <T> each(
        list: BoundPath<List<T>>,
        block: ItemScopeBuilder.(T) -> Unit,
    )
}

@TypewriterDsl
interface ExportBuilder {
    /** Naming this resource gives the value of [field]; a field holding a `Var<T, _>` reads as its `T`. */
    fun value(field: FieldPath)
}

/** The provider codegen emits for one `@TypewriterDynamicProvider` object. */
interface GeneratedDynamicProvider : DynamicProvider

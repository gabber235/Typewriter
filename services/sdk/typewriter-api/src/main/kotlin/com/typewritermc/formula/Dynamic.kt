package com.typewritermc.formula

import com.typewritermc.authoring.AuthoredReads
import com.typewritermc.authoring.BoundPath
import com.typewritermc.authoring.FieldPath
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.checking.DraftType
import com.typewritermc.dsl.TypewriterDsl
import com.typewritermc.identity.Engine
import com.typewritermc.stored.Reported
import com.typewritermc.stored.ReportedChoices
import com.typewritermc.types.Ref
import com.typewritermc.types.catalog.BindKey
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.reflect.KClass
import kotlin.reflect.KProperty1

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

    /** The links of [relation] lead a chain on, from the resource at its first end to the entry at its second. */
    fun chains(relation: RelationId)

    /**
     * Resources of [definition] and its subtypes can begin a chain, which then carries nothing yet. A link into an entry
     * that nothing leads to from such a resource is followed by no chain.
     */
    fun begins(definition: TypeDefinitionId)

    /**
     * What a chain carries on once it follows a link in the field [links], for every resource of the type that field
     * belongs to and its subtypes. Entries after it read [outputs] by name, checked against what is declared here, and an
     * entry that gives anything else fails when it runs. Only the artifact that declares the type may say this.
     */
    fun produces(
        links: FieldPath,
        outputs: OutputsBuilder.() -> Unit,
    )

    /**
     * What the links in the field [links] give is there only after the changes of the entry are decided: they are followed
     * when those were refused, or an engine follows them once the realm made those. So its own changes never read what those
     * links alone give. Only the artifact that declares the type may say this.
     */
    fun afterChanges(links: FieldPath)

    /**
     * Each top level `let` in the field [changes] goes along every link of the entry, so the entries after it read it by its
     * name. It does not go along the links in [except], which are followed when those changes were refused. Only the
     * artifact that declares the type may say this.
     */
    fun keeps(
        changes: FieldPath,
        except: FieldPath,
    )

    /**
     * The field [inputs], a list of [Parameter], says what every link into a resource of the type that field belongs to
     * fills in. The formulas of that resource and of the entries after it read each input by name. Only the artifact that
     * declares the type may say this.
     */
    fun takes(inputs: FieldPath)

    /**
     * Every link into a resource of [definition] and its subtypes also fills in [name], a [type], whatever its creator
     * asks for. Codegen says this for the player a handler of an entry asks for.
     */
    fun takes(
        definition: TypeDefinitionId,
        name: String,
        type: TypeUse,
    )

    /**
     * Each value of the key type of [reported] in content must be one the game servers have. A server that lacks it
     * blocks publication, and one that never reported gives a warning. Only the artifact that declares the key type may
     * say this.
     *
     * With [Engine] as its key type, [reported] is what a server says of itself, such as its game version. Any artifact
     * may say that. Formulas read each field from the server, as in `event.engine.gameVersion`, and nothing has to exist.
     */
    fun reported(reported: Reported<*, *, *>)

    /**
     * Creators pick each value of the type of [choices] by what servers say of the reported value it holds. The editor of
     * its fields stays below that picker. Only the artifact that declares the type may say this.
     */
    fun choices(choices: ReportedChoices<*, *, *>)

    /**
     * What must also hold for each value of [type] and its subtypes on every server that has the [key] it holds, such as
     * a height between the top and the bottom of its world. [problem] tells a creator what is wrong, given what that
     * server says of the key, or is null when the value fits. It is about [field], or about the whole value.
     */
    fun <V : Any, K : Any, F : Any> fits(
        type: KClass<V>,
        reported: Reported<K, *, F>,
        key: (V) -> K,
        field: KProperty1<V, *>? = null,
        problem: (V, F) -> String?,
    )

    /**
     * What a creator should know about each value of [type] and its subtypes on every server that has the [key] it
     * holds, such as formatting an older server shows as plain text. It is [fits] for a value that still works, so the
     * [problem] is a warning and never blocks publication.
     */
    fun <V : Any, K : Any, F : Any> warns(
        type: KClass<V>,
        reported: Reported<K, *, F>,
        key: (V) -> K,
        field: KProperty1<V, *>? = null,
        problem: (V, F) -> String?,
    )

    /**
     * What must hold for each value of [type] and its subtypes on every server, given what that server says of itself in
     * [reported], such as that an item needs a newer game version. [problem] is as in [fits].
     */
    fun <V : Any, F : Any> fitsServer(
        type: KClass<V>,
        reported: Reported<Engine, *, F>,
        field: KProperty1<V, *>? = null,
        problem: (V, F) -> String?,
    )

    /**
     * Lets formulas write out a value of [type] as its name after [domain] and [name], such as
     * `minecraft.block.diamond_ore`. [read] gives the value a written name means, and throws with words for a creator
     * when it means none. It is asked while a formula is checked, so it must depend on nothing but that name. Only the
     * artifact that declares the type may say this.
     */
    fun <K : Any> literals(
        domain: String,
        name: String,
        type: KClass<K>,
        read: (String) -> K,
    )
}

/** The outputs of one link field. Every link gives them all. One of a nullable type reads as null when a handler left it out. */
@TypewriterDsl
interface OutputsBuilder {
    /** An output called [name] of [type]. */
    fun field(
        name: String,
        type: TypeUse,
    )

    /**
     * An output called [name] of what [type] is for the resource, such as the event an event entry is about. With a type
     * parameter a bind computes, the content of the resource decides the type.
     */
    fun field(
        name: String,
        type: BindParameter<*>,
    )

    /**
     * An output for each field of the record that [type] is for the resource, under the name of that field, so the content
     * decides which there are. An output that is declared by its own name goes before a field that is called the same.
     */
    fun fieldsOf(type: BindParameter<*>)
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
    ) {
        /** Whether this is a type the content gives beside its type parameters, and none of those. */
        internal var isBeside: Boolean = false
            private set

        /**
         * Another type the content of a resource gives, which no type parameter means. A bind computes it as it does the
         * type of a parameter, and formulas that read what the resource stores are given values of it.
         */
        @OptIn(GeneratedSdkApi::class)
        fun beside(name: String): BindParameter<D> = BindParameter(key.copy(name = name), draft).also { it.isBeside = true }
    }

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

    /**
     * The type called [name] that the content of the resource this link names gives [beside][BindParameter.beside] its type
     * parameters. Fails the bind when the resource is gone or its type does not resolve.
     */
    fun Ref<*, *>.typeBeside(name: String): TypeUse
}

/** What one hook says about one resource. It reads authored content through its own receiver. */
@TypewriterDsl
interface DynamicBuilder : AuthoredReads {
    /**
     * Declares a writable export. [holds] is a field holding the [Holds] that says what is stored and what it reads as
     * where nothing is. [requirements] is a field holding the list of [com.typewritermc.stored.Requirement] every written
     * value must meet, and [keys] one holding the list of [Parameter] that say which value is meant. Without keys there is one value.
     */
    fun stored(
        holds: FieldPath,
        requirements: FieldPath? = null,
        keys: FieldPath? = null,
    )

    /**
     * Declares an export that overrides can change and nothing can write, such as the weather. [holds] is a field holding the
     * [Holds] that says what it is without an override, and [keys] one holding the list of [Parameter] that say which value
     * is meant.
     */
    fun given(
        holds: FieldPath,
        keys: FieldPath,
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

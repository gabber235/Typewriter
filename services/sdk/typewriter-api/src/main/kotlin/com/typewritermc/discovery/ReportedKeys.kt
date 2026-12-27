package com.typewritermc.discovery

import com.typewritermc.authoring.root
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineDefinition
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Reported
import com.typewritermc.stored.ReportedChoices
import com.typewritermc.stored.ServerReport
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeId
import skirout.editor.v1.type_catalog.ValuePath
import kotlin.reflect.KClass
import kotlin.reflect.KProperty1

/** One [Reported] an extension registered, with the declared types of its [key], its [report] and its [fact]. */
class ReportedKey internal constructor(
    val key: TypeDefinitionId,
    val report: TypeDefinitionId,
    val fact: TypeDefinitionId,
    internal val source: Reported<*, *, *>,
) {
    /** Whether this is what a server says of itself, so its only value is the engine that reports. */
    val isOfServer: Boolean get() = key == EngineDefinition.id

    /** What names this among everything servers report: the type of its values, or its report when that is about the server itself. */
    val asked: TypeDefinitionId get() = if (isOfServer) report else key

    val label: String get() = source.label
    val open: Boolean get() = source.open

    /** How a creator writes [value], which is one of the key type. */
    @Suppress("UNCHECKED_CAST")
    fun named(value: Any): String = (source.named as (Any) -> String)(value)

    /** The value a creator wrote as [text], or null when it is none or a creator cannot write one out. */
    fun written(text: String): Any? = source.written?.let { read -> runExtension({ read(text) }) { null } }

    /** What a server says with [fact], in words for a creator, or null when the extension gives none. */
    @Suppress("UNCHECKED_CAST")
    fun describe(fact: Any): String? = (source.describe as ((Any) -> String)?)?.invoke(fact)

    /** What [report] says of each value its server has, or null when that server cannot tell which it has. */
    @Suppress("UNCHECKED_CAST")
    fun facts(report: ServerReport): Map<Any, Any>? = (source.facts as (ServerReport) -> Map<Any, Any>?)(report)

    /** Where the report of [engine] is stored, whose only key is the engine. */
    fun place(engine: Engine): Place {
        val declared = Declaration.Declared((report.typeId as TypeId.DeclaredWrapper).value.value)
        return Place(declared, mapOf(ServerReport::engine.name to Owner.One(engine)), ValuePath.root)
    }
}

/** What a server that did report, and can tell what it has, says of one value: its [fact], or null when it lacks the value. */
class ReportedAnswer(
    val fact: Any?,
)

/** What must hold on a server for a value that holds a value of [reported], or for any value when that is of the server. */
class ReportedLimit internal constructor(
    val reported: ReportedKey,
    /** The field of the value a problem is about, or null for the whole value. */
    val field: String?,
    /** Whether a problem blocks publication. Otherwise it is a warning. */
    val blocks: Boolean,
    private val keyOf: (Any) -> Any,
    private val problemOf: (Any, Any) -> String?,
) {
    /** The reported value [value] holds. */
    fun key(value: Any): Any = keyOf(value)

    /** Why [value] does not fit a server that says [fact] of its key, or null when it does. */
    fun problem(
        value: Any,
        fact: Any,
    ): String? = problemOf(value, fact)
}

/** Everything the loaded extensions said about what servers report, by the declared types of the values it is about. */
class ReportedKeys internal constructor(
    private val keys: Map<TypeDefinitionId, ReportedKey>,
    private val servers: Map<TypeDefinitionId, ReportedKey>,
    private val limits: Map<TypeDefinitionId, List<ReportedLimit>>,
    private val choices: Map<TypeDefinitionId, ReportedChoice>,
    /** What formulas read each field a server says of a value with. */
    val functions: List<FormulaFunction>,
) {
    /** The types of the reports a realm needs. */
    val reports: Set<TypeDefinitionId> get() = (keys.values + servers.values).mapTo(linkedSetOf()) { it.report }

    /** What servers report about values of [type], or null when they report nothing about them. */
    fun key(type: TypeDefinitionId): ReportedKey? = keys[type]

    /** What a creator picks values of [type] by, or null when servers say nothing that helps to pick one. */
    fun choice(type: TypeDefinitionId): ReportedChoice? = choices[type] ?: keys[type]?.let { ReportedChoice(type, it) }

    /** What goes by [id] as its [ReportedKey.asked], or null when nothing does. */
    fun asked(id: TypeDefinitionId): ReportedKey? = keys[id] ?: servers[id]

    fun limits(type: TypeDefinitionId): List<ReportedLimit> = limits[type].orEmpty()

    /** Whether a value of [type] can be right on one server and wrong on another. */
    fun concerns(type: TypeDefinitionId): Boolean = type in keys || type in limits

    companion object {
        val NONE = ReportedKeys(emptyMap(), emptyMap(), emptyMap(), emptyMap(), emptyList())
    }
}

/** What one provider registered, before load knows the types every artifact declares. */
internal class ReportedRegistrations {
    val keys = mutableListOf<Reported<*, *, *>>()
    val limits = mutableListOf<LimitRegistration>()
    val choices = mutableListOf<ReportedChoices<*, *, *>>()
}

internal class LimitRegistration(
    val reported: Reported<*, *, *>,
    val field: String?,
    val type: KClass<*>,
    val keyOf: (Any) -> Any,
    val problemOf: (Any, Any) -> String?,
    val blocks: Boolean = true,
) {
    fun warning() = LimitRegistration(reported, field, type, keyOf, problemOf, blocks = false)

    companion object {
        @Suppress("UNCHECKED_CAST")
        fun <V : Any, K : Any, F : Any> of(
            type: KClass<V>,
            reported: Reported<K, *, F>,
            key: (V) -> K,
            field: KProperty1<V, *>?,
            problem: (V, F) -> String?,
        ) = LimitRegistration(reported, field?.name, type, key as (Any) -> Any, problem as (Any, Any) -> String?)

        @Suppress("UNCHECKED_CAST")
        fun <V : Any, F : Any> ofServer(
            type: KClass<V>,
            reported: Reported<Engine, *, F>,
            field: KProperty1<V, *>?,
            problem: (V, F) -> String?,
        ) = LimitRegistration(reported, field?.name, type, { error("A server is asked of itself.") }, problem as (Any, Any) -> String?)
    }
}

/**
 * Joins what each provider says servers report. Load drops, and adds to the failures, a registration whose types nobody
 * declares, one for a key type another artifact declares, a second one for the same key type, and a limit or choices on a
 * key nobody registered. Any artifact may say what servers report of themselves, unless formulas already read a fact of
 * that name.
 */
internal class ReportedCollection(
    private val declarations: List<OwnedTypeDeclaration>,
) {
    private val said = mutableListOf<Pair<OwnedDynamic, ReportedRegistrations>>()

    fun add(
        owned: OwnedDynamic,
        registrations: ReportedRegistrations,
    ) {
        said += owned to registrations
    }

    fun collect(failures: MutableList<DynamicRegistrationFailure>): ReportedKeys {
        val found = Found()
        said.forEach { (owned, registrations) ->
            registrations.keys.forEach { source ->
                found.add(owned, source)?.let { (code, message) ->
                    failures += DynamicRegistrationFailure(owned, code, IllegalArgumentException(message))
                }
            }
        }
        val every = found.keys.values + found.servers.values
        val choices = choicesOf(found.keys, failures)
        if (every.isEmpty()) return ReportedKeys.NONE
        return ReportedKeys(found.keys, found.servers, limitsOf(every, failures), choices, found.functions)
    }

    /** What load kept so far. */
    private inner class Found {
        val keys = linkedMapOf<TypeDefinitionId, ReportedKey>()
        val servers = linkedMapOf<TypeDefinitionId, ReportedKey>()
        val functions = mutableListOf<FormulaFunction>()
        private val serverFacts = mutableSetOf<String>()

        /** Keeps [source] of [owned], or gives the code of what is wrong with it and says it in words. */
        fun add(
            owned: OwnedDynamic,
            source: Reported<*, *, *>,
        ): Pair<String, String>? {
            val report = declarationOf(source.report)
            val fact = declarationOf(source.fact)
            val declared = declarationOf(source.key)
            val key = if (source.key == Engine::class) EngineDefinition.id else declared?.definition?.id
            if (key == null || report == null || fact == null) {
                return "reported_unknown_type" to "What servers report about a ${source.label} uses a type nobody declares."
            }
            val reported = ReportedKey(key, report.definition.id, fact.definition.id, source)
            val read = reported.functions(fact.definition)
            return if (reported.isOfServer) addServer(reported, read) else addKey(owned, declared, reported, read)
        }

        private fun addServer(
            reported: ReportedKey,
            read: List<FormulaFunction>,
        ): Pair<String, String>? {
            val twice = read.map { it.name }.firstOrNull { it in serverFacts }
            if (twice != null) return "duplicate_server_fact" to "Formulas already read another `$twice` of a server."
            if (reported.report in servers) return "duplicate_server_fact" to "This report already says what a server is."
            servers[reported.report] = reported
            read.mapTo(serverFacts) { it.name }
            functions += read
            return null
        }

        private fun addKey(
            owned: OwnedDynamic,
            declared: OwnedTypeDeclaration?,
            reported: ReportedKey,
            read: List<FormulaFunction>,
        ): Pair<String, String>? {
            if (declared?.origin?.artifact != owned.origin.artifact) {
                return "reported_foreign_type" to "Only the artifact that declares a ${reported.label} may say what reports it."
            }
            if (reported.key in keys) return "duplicate_reported" to "Another report already lists every ${reported.label}."
            keys[reported.key] = reported
            functions += read
            return null
        }
    }

    private fun choicesOf(
        keys: Map<TypeDefinitionId, ReportedKey>,
        failures: MutableList<DynamicRegistrationFailure>,
    ): Map<TypeDefinitionId, ReportedChoice> {
        val choices = linkedMapOf<TypeDefinitionId, ReportedChoice>()
        said.forEach { (owned, registrations) ->
            registrations.choices.forEach { source ->
                val declared = declarationOf(source.type)
                val reported = keys.values.firstOrNull { it.source === source.reported }
                val refused =
                    when {
                        declared == null || declared.origin.artifact != owned.origin.artifact -> {
                            "choices_foreign_type" to "Only the artifact that declares a type may say how creators pick it."
                        }

                        reported == null -> {
                            "choices_unknown_reported" to "No report lists every ${source.reported.label}, so nothing can be picked by it."
                        }

                        declared.definition.id in choices || declared.definition.id in keys -> {
                            "duplicate_choices" to "Something else already says how creators pick this type."
                        }

                        else -> {
                            choices[declared.definition.id] = ReportedChoice(declared.definition.id, reported, source)
                            null
                        }
                    }
                refused?.let { (code, message) ->
                    failures += DynamicRegistrationFailure(owned, code, IllegalArgumentException(message))
                }
            }
        }
        return choices
    }

    private fun limitsOf(
        every: List<ReportedKey>,
        failures: MutableList<DynamicRegistrationFailure>,
    ): Map<TypeDefinitionId, List<ReportedLimit>> {
        val limits = linkedMapOf<TypeDefinitionId, MutableList<ReportedLimit>>()
        said.forEach { (owned, registrations) ->
            registrations.limits.forEach { limit ->
                val reported = every.firstOrNull { it.source === limit.reported }
                if (reported == null) {
                    val message = "No report lists every ${limit.reported.label}, so nothing can fit it."
                    failures += DynamicRegistrationFailure(owned, "limit_unknown_reported", IllegalArgumentException(message))
                } else {
                    val registered = ReportedLimit(reported, limit.field, limit.blocks, limit.keyOf, limit.problemOf)
                    holdersOf(limit.type).forEach { limits.getOrPut(it) { mutableListOf() } += registered }
                }
            }
        }
        return limits
    }

    private fun declarationOf(type: KClass<*>): OwnedTypeDeclaration? = declarations.firstOrNull { it.nativeClass == type }

    /** Every declared type whose values are values of [type]. */
    private fun holdersOf(type: KClass<*>): List<TypeDefinitionId> =
        declarations
            .filter { declaration -> declaration.nativeClass?.let { type.java.isAssignableFrom(it.java) } == true }
            .map { it.definition.id }
            .distinct()
}

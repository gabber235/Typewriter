package com.typewritermc.formula.values

import com.typewritermc.authoring.field
import com.typewritermc.authoring.root
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.Row
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.named
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.DeclarationOwner
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath

data class ConfigurationProblem(
    val field: String,
    val code: String,
    val message: String,
)

/** Check effective presence without executing a player's expressions or materializing an effective record. */
data class ConfigurationProblems(
    val sources: ConfigurationSources,
    val slot: DeclarationOwner,
) : Query<ValueSource, List<ConfigurationProblem>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): List<ConfigurationProblem> {
        val root = StandardTypes.Patch.id.use(listOf(sources.style))
        return inspect(root, ValuePath.root, emptyList())
    }

    context(reads: QueryReads<ValueSource>)
    private fun inspect(
        patch: TypeUse,
        parent: ValuePath,
        names: List<String>,
        unopened: Set<TypeDefinitionId> = emptySet(),
    ): List<ConfigurationProblem> {
        val catalog = valuesOf(reads).catalog
        val checked =
            catalog.resolve(patch) as? Resolution.Ready
                ?: return listOf(
                    ConfigurationProblem(
                        names.joinToString(".").ifEmpty {
                            "record"
                        },
                        "configuration_invalid",
                        "The configuration type cannot be resolved.",
                    ),
                )
        return checked.value.schema.fields.flatMap { field ->
            val path = parent.field(field.key)
            val label = names + field.key
            val source = terminal(ConfigurationCursor(sources, slot, path))
            val nested = field.type.named?.takeIf { it.definition == StandardTypes.Patch.id }
            val name = label.joinToString(".")
            when {
                source != null -> {
                    if (nested != null && source.isPatch()) inspect(field.type, path, label) else emptyList()
                }

                nested != null -> {
                    // A required recursive record cannot be supplied by descending through the same absent field forever.
                    val target = requireNotNull(nested.arguments.single().named).definition
                    if (target in unopened) missing(name) else inspect(field.type, path, label, unopened + target)
                }

                else -> {
                    val at = ValueLocation(resource = sources.section, path = path)
                    checkDefault(name, at)
                }
            }
        }
    }

    private fun missing(name: String) = listOf(ConfigurationProblem(name, "configuration_missing", "A value is required."))

    context(reads: QueryReads<ValueSource>)
    private fun checkDefault(
        name: String,
        at: ValueLocation,
    ): List<ConfigurationProblem> {
        val fallback = reads.read(ConfigurationDefault(requireNotNull(sources.style.named), at)) ?: return missing(name)
        if (fallback.stored.second == DataValue.UNFILLED) return missing(name)
        val sites = reads.read(FormulasOf(at.resource, fallback.owner))
        val site = sites.firstOrNull { it.holder == fallback.at } ?: return emptyList()
        val checked =
            reads.read(CheckFormula(site.at, fallback.owner))
                ?: return listOf(ConfigurationProblem(name, "formula_computed_function", "A function needs a stored body."))
        return checked.problems.map { ConfigurationProblem(name, it.code, it.message) }
    }

    context(reads: QueryReads<ValueSource>)
    private fun ConfigurationContribution.isPatch(): Boolean {
        val shape = reads.read(Row(RecordValues, at)) as? ValueShape.Named
        return projection.segments.isEmpty() && shape?.type?.definition == StandardTypes.Patch.id
    }

    /** A formula that reads inherited needs the next contribution even when its player inputs are unavailable here. */
    context(reads: QueryReads<ValueSource>)
    private fun terminal(start: ConfigurationCursor): ConfigurationContribution? {
        var cursor = start
        while (true) {
            val source = reads.read(cursor) ?: return null
            val site = reads.read(FormulasOf(source.at.resource)).firstOrNull { it.holder == source.at && it.inherits } ?: return source
            val checked = reads.read(CheckFormula(site.at)) ?: return source
            if ("inherited" !in checked.reads.context) return source
            cursor = source.inherited
        }
    }
}

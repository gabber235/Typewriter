package com.typewritermc.engine.values

import com.typewritermc.discovery.CatalogAssembly
import com.typewritermc.formula.CoreFormulas
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.types.use

/**
 * What formulas on an engine call and name, fixed for one deployment: the formula functions its providers and core give
 * by source name, and its code types by the source name formulas write, each with the extension that declares it.
 */
class EngineFormulas(
    val functions: Map<String, List<FormulaFunction>>,
    val typeNames: Map<String, List<CatalogType>>,
) {
    /** Every extension that declares a code type, which formulas qualify code types by. */
    val typeExtensions: Set<ExtensionName> = typeNames.values.flatMapTo(linkedSetOf()) { types -> types.map { it.extension } }

    companion object {
        /** The formula functions and code type names of [assembly], the catalog a deployment assembled. */
        fun of(assembly: CatalogAssembly): EngineFormulas =
            EngineFormulas(
                functions = (assembly.providers.formulas().map { it.function } + CoreFormulas.functions).groupBy { it.name },
                typeNames =
                    assembly.editorCatalog.types.groupBy(
                        { it.name },
                        { CatalogType(it.definition.id.use(), ExtensionName.of(it.extension)) },
                    ),
            )
    }
}

package com.typewritermc.engine.values.testing

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.patch
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.configurations.ConfigurationSet
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.ConfigurationSets
import com.typewritermc.configurations.Configurations
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.engine.overrides.OverrideEntry
import com.typewritermc.engine.overrides.OverrideEntryDefinition
import com.typewritermc.engine.overrides.OverrideEntryFields
import com.typewritermc.engine.pages.ManifestPage
import com.typewritermc.engine.pages.ManifestPageDefinition
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.PriorityDefinition
import com.typewritermc.events.priority
import com.typewritermc.formula.FilledInputDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.InputValue
import com.typewritermc.formula.InputValueDefinition
import com.typewritermc.formula.Var
import com.typewritermc.formula.VarDefinition
import com.typewritermc.identity.EngineDefinition
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.functionUse
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.TypeUse
import kotlin.time.Duration

/** A manifest page named [id] in the book [book]. */
fun manifestPage(
    id: String,
    book: String = "book",
): PublishedResource = PublishedResource(id, ManifestPageDefinition.id.use(), ManifestPage(Ref(ResourceId(book)), id))

/** The configurations of a realm that gives each of these resources a priority, and [everywhere] to the rest. */
fun priorities(
    vararg of: Pair<String, Int>,
    everywhere: Int? = null,
): Array<PublishedResource> {
    val section = Ref<ConfigurationSets.Member, Configurations>(ResourceId("configurations"))
    val scopes =
        of.map { (id, priority) -> ConfigurationScope.Targeted(setOf(Ref(ResourceId(id)))) to priority } +
            listOfNotNull(everywhere?.let { ConfigurationScope.Realm to it })
    val sets =
        scopes.mapIndexed { index, (scope, number) ->
            PublishedResource(
                "priority $index",
                ConfigurationSetDefinition.of(PriorityDefinition).typeUse,
                ConfigurationSet(section, "priority $index", scope, PriorityDefinition.patch { priority(number) }),
            )
        }
    val held = Configurations(sets.map { Ref(ResourceId(it.id)) })
    return arrayOf(PublishedResource(section.target.value, ConfigurationsDefinition.typeUse, held), *sets.toTypedArray())
}

/**
 * An override named [id] of [variable], which holds a [type], or of its [field]. [lines] says which keys it is about: each a
 * formula of the type before it, for the key at that place in the list of the variable.
 */
fun override(
    id: String,
    variable: String,
    type: TypeUse,
    value: Formula,
    during: Formula = formula("true"),
    field: String = "",
    lines: Map<Int, Pair<TypeUse, Formula>> = emptyMap(),
    page: String = "manifest",
    keepLonger: Duration = Duration.ZERO,
): PublishedResource {
    fun lineId(key: Int) = ItemId(value = "line $key")
    val items =
        lines.map { (key, line) ->
            val given =
                DataValue.record(
                    InputValue<*>::input.name to DataValue.StringValueWrapper(inputId(key)),
                    InputValue<*>::value.name to DataValue.UNFILLED,
                )
            ListItem(id = lineId(key), value = DataValue.named(InputValueDefinition.id.namedUse(listOf(line.first)), given))
        }
    val context = listOf("engine" to EngineDefinition.id.use())
    val said =
        lines.entries.associate { (key, line) ->
            val (of, formula) = line
            val value: Any = Var.Computed<Any?, InteractionContext>(formula)
            OverrideEntryFields.keys.path
                .item(lineId(key))
                .field(InputValue<*>::value.name) to
                (VarDefinition.id.use(listOf(of, functionUse(context = context, result = of))) to value)
        }
    val list = StandardTypes.list.namedUse(listOf(FilledInputDefinition.id.use()))
    return PublishedResource(
        id,
        OverrideEntryDefinition.id.use(listOf(type)),
        OverrideEntry<Any?>(
            page = Ref(ResourceId(page)),
            name = id,
            placement = GraphPlacement(),
            variable = Ref(ResourceId(variable)),
            field = field,
            during = Var.Computed(during),
            result = Var.Computed(value),
            keepLonger = keepLonger,
        ),
        parts = mapOf(OverrideEntryFields.keys.path to DataValue.named(list, DataValue.listValue(items))),
        typed = said,
    )
}

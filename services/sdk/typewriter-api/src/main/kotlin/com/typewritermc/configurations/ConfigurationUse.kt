package com.typewritermc.configurations

import com.typewritermc.authoring.ConcreteRecord
import com.typewritermc.authoring.TypeArgument
import com.typewritermc.types.Resource
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.named
import skirout.editor.v1.type_catalog.NamedTypeUse

/** The applied types that discovery and publication can inspect without knowing the Kotlin arguments. */
sealed interface ConfigurationSlot {
    val owner: NamedTypeUse
    val style: NamedTypeUse
}

/** A named use of a style. Two properties with the same owner and style represent distinct reads. */
class ConfigurationUse<O : Resource, T> internal constructor(
    override val owner: NamedTypeUse,
    override val style: NamedTypeUse,
) : ConfigurationSlot

/**
 * Declare a slot on an Authoring object. Its generated provider supplies the stable declaration identity. A slot on a type
 * that others extend is on each of those too.
 */
fun <O : Resource, T> TypeArgument<O>.configured(style: ConcreteRecord<T>): ConfigurationUse<O, T> =
    ConfigurationUse(requireNotNull(typeUse.named) { "Only a resource can use a style." }, style.appliedRecord)

/** Whether a resource of the type [owner] has this slot, by its own type or by one that extends. */
fun ConfigurationSlot.isOn(
    owner: NamedTypeUse,
    catalog: CheckedCatalog,
): Boolean = this.owner == owner || (this.owner.arguments.isEmpty() && catalog.isNominalSubtype(owner.definition, this.owner.definition))

/** A handler without an owning resource reads from the configurations section itself. */
fun <T> realmConfiguration(style: ConcreteRecord<T>): ConfigurationUse<Configurations, T> = ConfigurationsDefinition.configured(style)

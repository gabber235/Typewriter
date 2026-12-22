package com.typewritermc.configurations

import com.typewritermc.authoring.ConcreteRecord
import com.typewritermc.types.Resource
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

/** Declare a slot on an Authoring object. Its generated provider supplies the stable declaration identity. */
fun <O : Resource, T> ConcreteRecord<O>.configured(style: ConcreteRecord<T>): ConfigurationUse<O, T> =
    ConfigurationUse(appliedRecord, style.appliedRecord)

/** A handler without an owning resource reads from the configurations section itself. */
fun <T> realmConfiguration(style: ConcreteRecord<T>): ConfigurationUse<Configurations, T> = ConfigurationsDefinition.configured(style)

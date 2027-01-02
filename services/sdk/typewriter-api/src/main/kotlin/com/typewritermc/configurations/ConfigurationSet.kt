package com.typewritermc.configurations

import com.typewritermc.authoring.CompilationUnit
import com.typewritermc.authoring.Patch
import com.typewritermc.authoring.RealmSection
import com.typewritermc.library.Importer
import com.typewritermc.library.Imports
import com.typewritermc.types.DeletionPolicy
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Owning
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.RelationDeletePolicy
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterType
import kotlinx.serialization.Contextual

/** The order here breaks ties between sets applying at the same owner. */
@TypewriterType(id = "2bd7642ebd064a4eb7688868019e8d59")
@TypewriterDisplay(name = "Configurations", description = "Set defaults for all your content or just " +
    "part of it.", icon = "material-symbols:tune")
data class Configurations(
    val sets: List<Ref<ConfigurationSets.Section, Configuration>> = emptyList(),
) : RealmSection,
    CompilationUnit

/** The section owns sets of different applied style types through this common endpoint. */
@TypewriterRecordContract
interface Configuration : Importer {
    val section: Ref<ConfigurationSets.Member, Configurations>
    val name: String
    val scope: ConfigurationScope
}

@TypewriterType(id = "3c644269ce914d508b47c31155fca6eb")
data class ConfigurationSet<T>(
    override val section: Ref<ConfigurationSets.Member, Configurations>,
    override val name: String,
    override val scope: ConfigurationScope,
    // Encoding a patch requires the applied catalog and its native bindings.
    @Contextual
    val values: Patch<T>,
    override val imports: Imports = Imports(),
) : Configuration

/** An empty target list applies nowhere. Only an explicit realm set applies everywhere. */
@TypewriterType(id = "5658e74c5ed5411fbed5d76699052cda")
sealed interface ConfigurationScope {
    @TypewriterDisplay(name = "Everywhere", description = "Sets a default that more specific settings can replace.", icon = "mdi:earth")
    data object Realm : ConfigurationScope

    @TypewriterDisplay(name = "Chosen content", description = "Applies to your choices and everything inside " +
        "them. An empty list turns these settings off.", icon = "mdi:target")
    data class Targeted(
        val targets: Set<Ref<ConfigurationTargets.Source, Resource>>,
    ) : ConfigurationScope

    @TypewriterDisplay(name = "One owner", description = "Applies to one owner and everything inside it. " +
        "Deleting the owner removes these settings too.", icon = "mdi:link-variant")
    data class Managed(
        val target: Ref<ManagedConfigurationTargets.Source, Resource>,
    ) : ConfigurationScope
}

@ReferenceContract("c0f0e4d4b14d44569834ead4fde1deb0")
interface ConfigurationSetsContract : Owning {
    @DeletionPolicy(RelationDeletePolicy.CASCADE)
    interface Section : One<Configurations>

    interface Member : Many<Configuration>
}

@ReferenceContract("7954d771f3704a1b9e7eab73f938a474")
interface ConfigurationTargetsContract {
    interface Source : Many<Configuration>

    @DeletionPolicy(RelationDeletePolicy.CLEAR)
    interface Target : Many<Resource>
}

@ReferenceContract("f6aedf2fed6b463a8e99f8b9aa9d4162")
interface ManagedConfigurationTargetsContract {
    interface Source : Many<Configuration>

    @DeletionPolicy(RelationDeletePolicy.CASCADE)
    interface Target : One<Resource>
}

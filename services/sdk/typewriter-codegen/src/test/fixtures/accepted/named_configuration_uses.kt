package fixture

import com.typewritermc.configurations.ConfigurationUse
import com.typewritermc.configurations.Configurations
import com.typewritermc.configurations.configured
import com.typewritermc.configurations.realmConfiguration
import com.typewritermc.discovery.Authoring
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.DiscoveryDomains
import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.discovery.GeneratedProviderLoader
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterType
import io.kotest.matchers.shouldBe
import java.nio.file.Path

@TypewriterType(id = "a0000000000000000000000000000942")
data class Banner(val label: String) : Resource

@TypewriterType(id = "a0000000000000000000000000000943")
data class Style(val shade: String)

object Appearance : Authoring {
    val title: ConfigurationUse<Banner, Style> = BannerDefinition.configured(StyleDefinition)
    val caption = BannerDefinition.configured(StyleDefinition)
    val global: ConfigurationUse<Configurations, Style> = realmConfiguration(StyleDefinition)
}

fun main(args: Array<String>) {
    fun slots(domain: com.typewritermc.discovery.DiscoveryDomainId) =
        GeneratedProviderLoader().load(
            listOf(GeneratedProviderArtifact(ArtifactId("fixture"), Path.of(args.single()))),
            DeploymentFacts(emptyMap()),
            domain,
        ).use { deployment ->
            val slots = deployment.providers.contributions.configurationUses
            slots.size shouldBe 3
            slots.map { it.origin.owner }.distinct().size shouldBe 3
            slots.map { it.use.style }.distinct() shouldBe listOf(StyleDefinition.appliedRecord)
            slots.count { it.use.owner == BannerDefinition.appliedRecord } shouldBe 2
            slots.single { it.use.owner != BannerDefinition.appliedRecord }.use.owner shouldBe Appearance.global.owner
            slots.map { it.origin.owner }.toSet()
        }
    slots(DiscoveryDomains.Execution) shouldBe slots(DiscoveryDomains.Realm)
}

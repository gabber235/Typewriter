package com.typewritermc.discovery

import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.ContributionSourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import java.lang.reflect.InvocationTargetException
import java.nio.file.Files
import java.nio.file.Path
import java.util.jar.JarEntry
import java.util.jar.JarOutputStream
import kotlin.reflect.KClass

val GeneratedProviderLoaderTest by testSuite {
    test("executable identity survives relocation and changes with source selection or deployment facts") {
        val directory = Files.createTempDirectory("provider_fingerprint")
        val first = providerArtifact(directory.resolve("first.jar"), "main")
        val relocated = providerArtifact(directory.resolve("relocated.jar"), "main")
        val changed = providerArtifact(directory.resolve("changed.jar"), "other")

        fun fingerprint(
            path: Path,
            facts: DeploymentFacts = DeploymentFacts(),
        ) = GeneratedProviderLoader()
            .load(
                listOf(GeneratedProviderArtifact(ArtifactId("test:stable"), path)),
                facts,
                DiscoveryDomains.Execution,
            ).use { it.executionFingerprint }
        val original = fingerprint(first)
        fingerprint(relocated) shouldBe original
        Files.copy(changed, first, java.nio.file.StandardCopyOption.REPLACE_EXISTING)
        (fingerprint(first) == original) shouldBe false
        (fingerprint(relocated, DeploymentFacts(mapOf("mode" to "different"))) == original) shouldBe false
    }

    test("deployment owners share constructor dependencies and borrowed services") {
        val service = FixtureRuntimeService()
        val owners =
            DeploymentRuntimeOwners(
                requireNotNull(OwnerConsumer::class.java.classLoader),
                mapOf(FixtureRuntimeServiceContract::class.java to service),
            )

        val first = owners.resolve(OwnerConsumer::class.java) as OwnerConsumer
        val second = owners.resolve(OwnerConsumer::class.java) as OwnerConsumer

        first shouldBe second
        first.service shouldBe service
    }

    test("a deployment owner whose constructor needs a missing service is refused naming that service") {
        val owners = DeploymentRuntimeOwners(requireNotNull(OwnerConsumer::class.java.classLoader), emptyMap())

        shouldThrow<IllegalArgumentException> { owners.resolve(OwnerConsumer::class.java) }.message shouldBe
            "No runtime service is registered for com.typewritermc.discovery.FixtureRuntimeServiceContract."
    }

    test("deployment owners whose constructors need each other are refused naming the cycle") {
        val owners = DeploymentRuntimeOwners(requireNotNull(OwnerConsumer::class.java.classLoader), emptyMap())

        shouldThrow<IllegalArgumentException> { owners.resolve(CycleOwnerA::class.java) }.message shouldBe
            "Runtime owner constructor cycle: com.typewritermc.discovery.CycleOwnerA then com.typewritermc.discovery.CycleOwnerB then com.typewritermc.discovery.CycleOwnerA"
    }

    test("deployment owners enforce exact deployment class identity") {
        val ownerClass = OwnerConsumer::class.java
        val deploymentLoader = requireNotNull(ownerClass.classLoader)
        val binaryName = ownerClass.name
        val resourceName = binaryName.replace('.', '/') + ".class"
        val bytecode = requireNotNull(deploymentLoader.getResourceAsStream(resourceName)).use { it.readBytes() }
        val foreignClass =
            object : ClassLoader(deploymentLoader) {
                override fun loadClass(
                    name: String,
                    resolve: Boolean,
                ): Class<*> {
                    if (name != binaryName) return super.loadClass(name, resolve)
                    val loaded = findLoadedClass(name)
                    val defined = loaded ?: defineClass(name, bytecode, 0, bytecode.size)
                    if (resolve) resolveClass(defined)
                    return defined
                }
            }.loadClass(binaryName)
        val owners = DeploymentRuntimeOwners(deploymentLoader, emptyMap())

        shouldThrow<IllegalArgumentException> { owners.resolve(foreignClass) }.message shouldBe
            "Runtime owner $binaryName belongs to a different deployment."
    }

    test("deployment owners clear constructor resolution after failure") {
        val owners =
            DeploymentRuntimeOwners(
                requireNotNull(FailingOwner::class.java.classLoader),
                emptyMap(),
            )

        repeat(2) {
            shouldThrow<InvocationTargetException> { owners.resolve(FailingOwner::class.java) }
                .cause
                ?.message shouldBe "construction failed"
        }
    }

    test("a constructor failure identifies its indexed provider") {
        val root = Files.createTempDirectory("generated-provider-failure")
        val artifact = providerArtifact(root.resolve("failed.jar"), "main", providerClass = BrokenProvider::class)
        val failure =
            shouldThrow<IllegalStateException> {
                GeneratedProviderLoader().load(
                    artifacts = listOf(GeneratedProviderArtifact(ArtifactId("test:broken"), artifact)),
                    facts = DeploymentFacts(),
                    domain = DiscoveryDomains.Execution,
                )
            }
        failure.message shouldBe "Cannot initialize com.typewritermc.discovery.BrokenProvider from test:broken."
        failure.cause?.message shouldBe "broken declaration"
    }

    test("identical shadow copies retain one physical provider owner") {
        val root = Files.createTempDirectory("generated-provider-identical")
        val first = providerArtifact(root.resolve("first.jar"), "main")
        val second = providerArtifact(root.resolve("second.jar"), "main")

        GeneratedProviderLoader()
            .load(
                artifacts =
                    listOf(
                        GeneratedProviderArtifact(ArtifactId("test:first"), first),
                        GeneratedProviderArtifact(ArtifactId("test:second"), second),
                    ),
                facts = DeploymentFacts(),
                domain = DiscoveryDomains.Execution,
            ).use { deployment ->
                deployment.providers.registrars
                    .single()
                    .origin.artifact shouldBe ArtifactId("test:first")
            }
    }

    test("shadow copies with conflicting index metadata are rejected") {
        val root = Files.createTempDirectory("generated-provider-metadata")
        val first = providerArtifact(root.resolve("first.jar"), "main")
        val second = providerArtifact(root.resolve("second.jar"), "other")

        shouldThrow<IllegalArgumentException> {
            GeneratedProviderLoader().load(
                artifacts =
                    listOf(
                        GeneratedProviderArtifact(ArtifactId("test:first"), first),
                        GeneratedProviderArtifact(ArtifactId("test:second"), second),
                    ),
                facts = DeploymentFacts(),
                domain = DiscoveryDomains.Execution,
            )
        }.message shouldBe
            "Generated provider class com.typewritermc.discovery.ShadowRegistrar has conflicting index metadata in " +
            "test:first, test:second."
    }

    test("shadow copies with conflicting class families are rejected") {
        val root = Files.createTempDirectory("generated-provider-classes")
        val first = providerArtifact(root.resolve("first.jar"), "main")
        val second = providerArtifact(root.resolve("second.jar"), "main", corruptClass = true)

        shouldThrow<IllegalArgumentException> {
            GeneratedProviderLoader().load(
                artifacts =
                    listOf(
                        GeneratedProviderArtifact(ArtifactId("test:first"), first),
                        GeneratedProviderArtifact(ArtifactId("test:second"), second),
                    ),
                facts = DeploymentFacts(),
                domain = DiscoveryDomains.Execution,
            )
        }.message shouldBe
            "Generated provider class com.typewritermc.discovery.ShadowRegistrar has conflicting physical definitions in " +
            "test:first, test:second."
    }

    test("shadow copies with conflicting referenced classes are rejected") {
        val root = Files.createTempDirectory("generated-provider-references")
        val first = providerArtifact(root.resolve("first.jar"), "main", referencedClass = byteArrayOf(1))
        val second = providerArtifact(root.resolve("second.jar"), "main", referencedClass = byteArrayOf(2))

        shouldThrow<IllegalArgumentException> {
            GeneratedProviderLoader().load(
                artifacts =
                    listOf(
                        GeneratedProviderArtifact(ArtifactId("test:first"), first),
                        GeneratedProviderArtifact(ArtifactId("test:second"), second),
                    ),
                facts = DeploymentFacts(),
                domain = DiscoveryDomains.Execution,
            )
        }.message shouldBe
            "Generated provider class com.typewritermc.discovery.ShadowRegistrar has artifacts with conflicting shared " +
            "classes: fixture/Referenced.class."
    }

    test("every pair of shadow copies is checked for conflicting referenced classes") {
        val root = Files.createTempDirectory("generated-provider-reference-pairs")
        val first = providerArtifact(root.resolve("first.jar"), "main")
        val second = providerArtifact(root.resolve("second.jar"), "main", referencedClass = byteArrayOf(1))
        val third = providerArtifact(root.resolve("third.jar"), "main", referencedClass = byteArrayOf(2))

        shouldThrow<IllegalArgumentException> {
            GeneratedProviderLoader().load(
                artifacts =
                    listOf(
                        GeneratedProviderArtifact(ArtifactId("test:first"), first),
                        GeneratedProviderArtifact(ArtifactId("test:second"), second),
                        GeneratedProviderArtifact(ArtifactId("test:third"), third),
                    ),
                facts = DeploymentFacts(),
                domain = DiscoveryDomains.Execution,
            )
        }.message shouldBe
            "Generated provider class com.typewritermc.discovery.ShadowRegistrar has artifacts with conflicting shared " +
            "classes: fixture/Referenced.class."
    }

    test("a formula provider with a wrong class is reported, not loaded") {
        val root = Files.createTempDirectory("generated-formula-provider")
        val artifact = providerArtifact(root.resolve("formula.jar"), "main", kind = GeneratedProviderKind.Formula)

        shouldThrow<IllegalArgumentException> {
            GeneratedProviderLoader().load(
                artifacts = listOf(GeneratedProviderArtifact(ArtifactId("fixture:formula"), artifact)),
                facts = DeploymentFacts(),
                domain = DiscoveryDomains.Realm,
            )
        }.message shouldBe
            "Generated formula provider com.typewritermc.discovery.ShadowRegistrar must implement " +
            "com.typewritermc.formula.GeneratedFormulaProvider."
    }

    test("rejects duplicate eligible registrar identity within one contribution source") {
        val root = Files.createTempDirectory("generated-registrar-identity")
        val first = providerArtifact(root.resolve("first.jar"), "common")
        val second = providerArtifact(root.resolve("second.jar"), "execution", providerClass = DuplicateRegistrarProvider::class)
        val source = ContributionSourceId("fixture")

        shouldThrow<IllegalArgumentException> {
            GeneratedProviderLoader().load(
                artifacts =
                    listOf(
                        GeneratedProviderArtifact(ArtifactId("fixture:first"), first, source),
                        GeneratedProviderArtifact(ArtifactId("fixture:second"), second, source),
                    ),
                facts = DeploymentFacts(),
                domain = DiscoveryDomains.Execution,
            )
        }.message shouldBe "Duplicate runtime registrar shadow.runtime in contribution source fixture."
    }

    listOf(DiscoveryDomains.Realm, DiscoveryDomains.Execution).forEach { domain ->
        test("binds only eligible registrars for ${domain.value} with their declared identity") {
            val root = Files.createTempDirectory("generated-registrar-domains")
            val execution = providerArtifact(root.resolve("execution.jar"), "execution")
            val realm = providerArtifact(root.resolve("realm.jar"), "realm", providerClass = RealmFixtureRegistrarProvider::class)
            ExecutionFixtureRegistrar.constructions = 0
            RealmFixtureRegistrar.constructions = 0
            GeneratedProviderLoader()
                .load(
                    artifacts =
                        listOf(
                            GeneratedProviderArtifact(ArtifactId("fixture:execution"), execution),
                            GeneratedProviderArtifact(ArtifactId("fixture:realm"), realm),
                        ),
                    facts = DeploymentFacts(),
                    domain = domain,
                ).use { deployment ->
                    val selected = deployment.providers.registrars.single()
                    selected.descriptor.id.value shouldBe if (domain == DiscoveryDomains.Realm) "realm.runtime" else "shadow.runtime"
                    selected.descriptor.domains shouldBe setOf(domain)
                    val eligibleConstructions =
                        if (domain == DiscoveryDomains.Realm) {
                            RealmFixtureRegistrar.constructions
                        } else {
                            ExecutionFixtureRegistrar.constructions
                        }
                    val excludedConstructions =
                        if (domain == DiscoveryDomains.Realm) {
                            ExecutionFixtureRegistrar.constructions
                        } else {
                            RealmFixtureRegistrar.constructions
                        }
                    eligibleConstructions shouldBe 1
                    excludedConstructions shouldBe 0
                }
        }
    }
}

class BrokenProvider : GeneratedRuntimeRegistrarProvider by ShadowRegistrar() {
    init {
        error("broken declaration")
    }
}

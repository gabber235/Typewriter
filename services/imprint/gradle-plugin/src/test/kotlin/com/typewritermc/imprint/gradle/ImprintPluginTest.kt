package com.typewritermc.imprint.gradle

import com.typewritermc.imprint.ArtifactKind
import com.typewritermc.imprint.ArtifactVersion
import com.typewritermc.imprint.CapabilityManifest
import com.typewritermc.imprint.EngineManifest
import com.typewritermc.imprint.EntryTypeId
import com.typewritermc.imprint.ExtensionManifest
import com.typewritermc.imprint.HostedRuntimeEntrypointMetadata
import com.typewritermc.imprint.HostedRuntimeEntrypointMetadataCodec
import com.typewritermc.imprint.IMPRINT_CONTRIBUTIONS_PATH
import com.typewritermc.imprint.IMPRINT_HANDLED_ENTRIES_PATH
import com.typewritermc.imprint.IMPRINT_MANIFEST_PATH
import com.typewritermc.imprint.IMPRINT_RUNTIME_ENTRYPOINTS_PATH
import com.typewritermc.imprint.ImprintManifestCodec
import com.typewritermc.imprint.PluginRequirement
import com.typewritermc.imprint.RealmManifest
import com.typewritermc.imprint.VersionConstraint
import com.typewritermc.imprint.gradle.testing.capabilityBuild
import com.typewritermc.imprint.gradle.testing.entries
import com.typewritermc.imprint.gradle.testing.extensionBuild
import com.typewritermc.imprint.gradle.testing.extensionWithCapability
import com.typewritermc.imprint.gradle.testing.fixture
import com.typewritermc.imprint.gradle.testing.javaLibraryBuild
import com.typewritermc.imprint.gradle.testing.javaType
import com.typewritermc.imprint.gradle.testing.readManifest
import com.typewritermc.imprint.gradle.testing.text
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.string.shouldNotContain
import org.gradle.testkit.runner.TaskOutcome

/** What a project declares and the JAR it gets. The suites of this file each start their own Gradle, side by side. */
val ImprintPluginTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("projects declare exactly one artifact with an exact version") {
        val fixture = fixture()
        fixture
            .build(
                """
                plugins { id("com.typewritermc.imprint") }
                typewriter {
                    engine {
                        id = "paper"
                        version = "1.2.3"
                        hostApi = "^1"
                    }
                }
                """.trimIndent(),
            ).output shouldContain "Typewriter engine paper 1.2.3"

        fixture
            .build(
                """
                plugins { id("com.typewritermc.imprint") }
                typewriter {
                    engine {
                        id = "paper"
                        version = "1"
                        hostApi = "^1"
                    }
                }
                """.trimIndent(),
                expectFailure = true,
            ).output shouldContain "Artifact version must use complete semantic version syntax"
    }

    test("extension common receives engine core and extension API") {
        val fixture = fixture("engineCore", "extensionApi")
        fixture.writeBuild("engineCore", javaLibraryBuild())
        fixture.writeBuild("extensionApi", javaLibraryBuild())
        fixture.write("engineCore/src/main/java/fixture/core/CoreType.java", javaType("fixture.core", "CoreType"))
        fixture.write("extensionApi/src/main/java/fixture/api/ApiType.java", javaType("fixture.api", "ApiType"))
        fixture.writeBuild(
            """
            plugins {
                kotlin("jvm") version "2.4.21"
                id("com.typewritermc.imprint")
            }
            dependencies {
                imprintEngineCore(project(":engineCore"))
                imprintExtensionApi(project(":extensionApi"))
            }
            typewriter {
                extension {
                    id = "typewritermc:quests"
                    version = "1.0.0"
                }
            }
            """.trimIndent(),
        )
        fixture.write(
            "src/common/kotlin/fixture/Common.kt",
            "package fixture\nclass Common(val core: fixture.core.CoreType, val api: fixture.api.ApiType)",
        )

        fixture.run("compileCommonKotlin").output shouldNotContain "Unresolved reference"
    }

    test("Imprint applies Kotlin serialization to artifact compilations") {
        val fixture = fixture()
        fixture.writeBuild(
            """
            plugins {
                kotlin("jvm") version "2.4.21"
                id("com.typewritermc.imprint")
            }
            dependencies {
                implementation("org.jetbrains.kotlinx:kotlinx-serialization-core:1.11.0")
            }
            typewriter {
                engineCapability {
                    id = "typewritermc:fixture"
                    version = "1.0.0"
                }
            }
            """.trimIndent(),
        )
        fixture.write(
            "src/main/kotlin/fixture/SerializableFixture.kt",
            """
            package fixture

            import kotlinx.serialization.ExperimentalSerializationApi
            import kotlinx.serialization.MetaSerializable

            @OptIn(ExperimentalSerializationApi::class)
            @MetaSerializable
            @Target(AnnotationTarget.CLASS)
            annotation class FixtureSerializable

            @FixtureSerializable
            data class Payload(val value: String)

            val payloadSerializer = Payload.serializer()
            """.trimIndent(),
        )

        fixture.run("compileKotlin").task(":compileKotlin")?.outcome shouldBe TaskOutcome.SUCCESS
    }

    test("capability JAR is thin and contains one canonical manifest") {
        val fixture = fixture("core", "capability")
        fixture.writeBuild("core", javaLibraryBuild())
        fixture.write("core/src/main/java/fixture/core/CoreType.java", javaType("fixture.core", "CoreType"))
        fixture.writeBuild(
            "capability",
            capabilityBuild(
                "typewritermc:items",
                dependencies = "dependencies { imprintEngineCore(project(\":core\")) }",
            ),
        )
        fixture.write(
            "capability/src/main/java/fixture/CapabilityCode.java",
            "package fixture; public class CapabilityCode { fixture.core.CoreType core; }",
        )
        fixture.write(
            "capability/build/generated/ksp/main/resources/$IMPRINT_CONTRIBUTIONS_PATH/fixture/entries.cbor",
            "opaque payload",
        )

        fixture.run(":capability:jar")
        val jar = fixture.singleJar("capability/build/libs")
        val manifest = jar.readManifest() as CapabilityManifest

        manifest.id.value shouldBe "typewritermc:items"
        manifest.contributions
            .single()
            .payload
            .decodeToString() shouldBe "opaque payload"
        jar.entries().count { it == IMPRINT_MANIFEST_PATH } shouldBe 1
        jar.entries().any { it.startsWith(IMPRINT_CONTRIBUTIONS_PATH) } shouldBe false
        jar.entries().contains("fixture/core/CoreType.class") shouldBe false
    }

    test("engine Shadow JAR bundles core capabilities, one merged manifest, and one provider index of every bundled project") {
        val fixture = fixture("platform", "engineCore", "base", "capability", "engine")
        fixture.writeBuild("platform", javaLibraryBuild())
        fixture.write(
            "platform/src/main/resources/$IMPRINT_CONTRIBUTIONS_PATH/types/book.cbor",
            "platform book",
        )
        fixture.write("platform/src/main/resources/META-INF/typewriter/generated-providers", "type\tfixture.PlatformProvider\tmain\n")
        fixture.writeBuild(
            "engineCore",
            """
            plugins { id("com.typewritermc.imprint") }
            typewriter { engineCore() }
            """.trimIndent(),
        )
        fixture.write("engineCore/src/main/java/fixture/core/CoreType.java", javaType("fixture.core", "CoreType"))
        fixture.write("engineCore/src/main/resources/META-INF/typewriter/generated-providers", "enginePart\tfixture.CoreProvider\tmain\n")
        fixture.write(
            "engineCore/src/main/resources/$IMPRINT_CONTRIBUTIONS_PATH/types/pages.cbor",
            "core pages",
        )
        fixture.writeBuild("base", capabilityBuild("typewritermc:base"))
        fixture.write("base/src/main/java/fixture/base/BaseType.java", javaType("fixture.base", "BaseType"))
        fixture.writeBuild(
            "capability",
            capabilityBuild(
                "typewritermc:items",
                requires = "capability(project(\":base\"), version = \"~1\")",
            ),
        )
        fixture.write("capability/src/main/java/fixture/items/ItemType.java", javaType("fixture.items", "ItemType"))
        fixture.write(
            "capability/build/generated/ksp/main/resources/$IMPRINT_CONTRIBUTIONS_PATH/fixture/items.cbor",
            "items",
        )
        fixture.writeBuild(
            "engine",
            """
            plugins { id("com.typewritermc.imprint") }
            dependencies {
                imprintEngineCore(project(":engineCore"))
                imprintPlatformApi(project(":platform"))
            }
            typewriter {
                engine {
                    id = "paper"
                    version = "1.0.0"
                    hostApi = "^1"
                    implements {
                        capability(project(":capability"), version = "^1")
                    }
                }
            }
            """.trimIndent(),
        )
        fixture.write("engine/src/main/java/fixture/paper/PaperEngine.java", javaType("fixture.paper", "PaperEngine"))
        fixture.write("engine/src/main/resources/META-INF/typewriter/generated-providers", "enginePart\tfixture.PaperProvider\tmain\n")
        fixture.writeBytes(
            "engineCore/src/main/resources/$IMPRINT_RUNTIME_ENTRYPOINTS_PATH",
            HostedRuntimeEntrypointMetadataCodec.encode(
                HostedRuntimeEntrypointMetadata(listOf("fixture.EngineEntrypoint")),
            ),
        )

        fixture.run(":engine:shadowJar")
        val jar = fixture.singleJar("engine/build/libs")
        val manifest = jar.readManifest() as EngineManifest

        jar.entries().contains("fixture/core/CoreType.class") shouldBe true
        jar.entries().contains("fixture/base/BaseType.class") shouldBe true
        jar.entries().contains("fixture/items/ItemType.class") shouldBe true
        jar.entries().contains("fixture/paper/PaperEngine.class") shouldBe true
        jar.entries().count { it == IMPRINT_MANIFEST_PATH } shouldBe 1
        jar.entries().contains(IMPRINT_RUNTIME_ENTRYPOINTS_PATH) shouldBe false
        jar.entries().count { it == "META-INF/typewriter/generated-providers" } shouldBe 1
        jar
            .text("META-INF/typewriter/generated-providers")
            .orEmpty()
            .lines()
            .filter(String::isNotBlank) shouldContainExactlyInAnyOrder
            listOf(
                "type\tfixture.PlatformProvider\tmain",
                "enginePart\tfixture.CoreProvider\tmain",
                "enginePart\tfixture.PaperProvider\tmain",
            )
        manifest.resolvedCapabilities.map { it.id.value } shouldContainExactly
            listOf("typewritermc:base", "typewritermc:items")
        val coreContribution = manifest.contributions.single { it.name.value == "core/pages.cbor" }
        coreContribution.source.value shouldBe "bundle:core"
        coreContribution.sourcePart shouldBe "main"
        coreContribution.producer.value shouldBe "types"
        coreContribution.payload.decodeToString() shouldBe "core pages"
        manifest.contributions
            .single { it.name.value == "platform/book.cbor" }
            .payload
            .decodeToString() shouldBe "platform book"
        manifest.contributions
            .single { it.name.value == "items.cbor" }
            .payload
            .decodeToString() shouldBe "items"
    }

    test("extension JAR records targets and resolved provenance without bundling them") {
        val fixture = fixture("capability", "extension")
        fixture.writeBuild("capability", capabilityBuild("typewritermc:items"))
        fixture.write("capability/src/main/java/fixture/items/ItemType.java", javaType("fixture.items", "ItemType"))
        fixture.writeBuild(
            "extension",
            """
            plugins {
                kotlin("jvm") version "2.4.21"
                id("com.typewritermc.imprint")
            }
            typewriter {
                extension {
                    id = "typewritermc:quests"
                    version = "2.0.0"
                    sourceSet("items") {
                        capabilities {
                            capability(project(":capability"), version = "^1")
                        }
                    }
                }
            }
            """.trimIndent(),
        )
        fixture.write(
            "extension/src/items/kotlin/fixture/ItemsExtension.kt",
            "package fixture\nclass ItemsExtension(val item: fixture.items.ItemType)",
        )

        fixture.run(":extension:jar")
        val jar = fixture.singleJar("extension/build/libs")
        val manifest = jar.readManifest() as ExtensionManifest

        manifest.sourceParts.map { it.name } shouldContainExactly listOf("common", "items")
        manifest.buildProvenance.single().kind shouldBe ArtifactKind.CAPABILITY
        jar.entries().contains("fixture/ItemsExtension.class") shouldBe true
        jar.entries().contains("fixture/items/ItemType.class") shouldBe false
    }

    test("external Maven artifacts use the same descriptor and constraint path") {
        val fixture = fixture()
        fixture.publishCapability("com.example", "items", "1.4.0", "typewritermc:items")
        fixture.writeBuild(
            """
            plugins { id("com.typewritermc.imprint") }
            repositories { maven { url = uri(rootProject.file("repository")) } }
            typewriter {
                extension {
                    id = "typewritermc:quests"
                    version = "1.0.0"
                    sourceSet("items") {
                        capabilities {
                            capability("com.example:items", version = "^1.3")
                        }
                    }
                }
            }
            """.trimIndent(),
        )

        fixture.run("jar")
        val manifest = fixture.singleJar("build/libs").readManifest() as ExtensionManifest

        manifest.buildProvenance.single().version shouldBe ArtifactVersion("1.4.0")
    }

    test("DSL version rejects a conflicting project version") {
        val fixture = fixture()
        fixture.writeBuild(
            """
            plugins { id("com.typewritermc.imprint") }
            version = "9.0.0"
            typewriter {
                engine {
                    id = "paper"
                    version = "1.0.0"
                    hostApi = "^1"
                }
            }
            """.trimIndent(),
        )

        fixture.run("typewriterInfo", expectFailure = true).output shouldContain
            "Project version 9.0.0 conflicts with Imprint artifact version 1.0.0"
    }
}

/** The parts of an artifact: what each may contain, see and use. */
val ImprintSourcePartsTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("extension tests compile and run against what every part declares, without the APIs only a host provides") {
        val fixture =
            fixture(
                "engineCore",
                "extensionApi",
                "items",
                "paper",
                "commonLibrary",
                "itemsLibrary",
                "commonRuntime",
                "hostApi",
                "vaultApi",
                "extension",
            )
        listOf("engineCore", "extensionApi", "commonLibrary", "itemsLibrary", "commonRuntime").forEach {
            fixture.writeBuild(it, javaLibraryBuild())
        }
        // No JVM can load these, so a test classpath that asked for one of them would fail to resolve.
        listOf("hostApi", "vaultApi").forEach {
            fixture.writeBuild(
                it,
                """
                ${javaLibraryBuild()}
                listOf("apiElements", "runtimeElements").forEach { name ->
                    configurations.named(name) { attributes.attribute(TargetJvmVersion.TARGET_JVM_VERSION_ATTRIBUTE, 99) }
                }
                """.trimIndent(),
            )
        }
        fixture.writeBuild("items", capabilityBuild("typewritermc:items"))
        fixture.writeBuild(
            "paper",
            """
            plugins { id("com.typewritermc.imprint") }
            typewriter {
                engine {
                    id = "paper"
                    version = "1.0.0"
                    hostApi = "^1"
                }
            }
            """.trimIndent(),
        )
        fixture.writeRuntimeEntrypoints("paper", "fixture.EngineEntrypoint")
        listOf(
            "engineCore" to "CoreType",
            "extensionApi" to "ApiType",
            "items" to "ItemType",
            "paper" to "PaperType",
            "commonLibrary" to "CommonLibrary",
            "itemsLibrary" to "ItemsLibrary",
            "commonRuntime" to "CommonRuntime",
            "hostApi" to "HostType",
            "vaultApi" to "Economy",
        ).forEach { (project, type) ->
            val packageName = "fixture.${project.lowercase()}"
            fixture.write("$project/src/main/java/${packageName.replace('.', '/')}/$type.java", javaType(packageName, type))
        }
        val declaration =
            extensionBuild(
                """
                val vault = plugin("Vault") { api(project(":vaultApi")) }
                sourceSet("items") {
                    capabilities { capability(project(":items"), version = "^1") }
                }
                sourceSet("paper") {
                    engine(project(":paper"), version = "^1")
                    uses(vault)
                }
                """,
                kotlin = true,
            )
        val dependencies =
            """
            dependencies {
                imprintEngineCore(project(":engineCore"))
                imprintExtensionApi(project(":extensionApi"))
                "commonImplementation"(project(":commonLibrary"))
                "commonRuntimeOnly"(project(":commonRuntime"))
                "itemsImplementation"(project(":itemsLibrary"))
                "paperCompileOnly"(project(":hostApi"))
            }
            configurations.named("paperCompileClasspath") {
                attributes.attribute(TargetJvmVersion.TARGET_JVM_VERSION_ATTRIBUTE, 99)
            }
            tasks.register<JavaExec>("runExtensionTest") {
                classpath = sourceSets.test.get().runtimeClasspath
                mainClass.set("fixture.ExtensionTest")
            }
            """.trimIndent()
        fixture.writeBuild("extension", "$declaration\n$dependencies")
        fixture.write(
            "extension/src/common/kotlin/fixture/Common.kt",
            """
            package fixture
            class Common(
                val core: fixture.enginecore.CoreType,
                val api: fixture.extensionapi.ApiType,
                val library: fixture.commonlibrary.CommonLibrary,
            )
            """.trimIndent(),
        )
        fixture.write(
            "extension/src/items/kotlin/fixture/Items.kt",
            "package fixture\nclass Items(val item: fixture.items.ItemType, val library: fixture.itemslibrary.ItemsLibrary)",
        )
        fixture.write(
            "extension/src/paper/kotlin/fixture/Paper.kt",
            """
            package fixture
            class Paper(val engine: fixture.paper.PaperType)
            class PaperHook(val host: fixture.hostapi.HostType, val economy: fixture.vaultapi.Economy)
            """.trimIndent(),
        )
        fixture.write(
            "extension/src/test/java/fixture/ExtensionTest.java",
            """
            package fixture;
            public class ExtensionTest {
                public static void main(String[] arguments) throws Exception {
                    new Common(
                        new fixture.enginecore.CoreType(),
                        new fixture.extensionapi.ApiType(),
                        new fixture.commonlibrary.CommonLibrary()
                    );
                    new Items(new fixture.items.ItemType(), new fixture.itemslibrary.ItemsLibrary());
                    new Paper(new fixture.paper.PaperType());
                    Class.forName("fixture.commonruntime.CommonRuntime");
                    System.out.println("every part ran");
                }
            }
            """.trimIndent(),
        )

        fixture.run(":extension:runExtensionTest").output shouldContain "every part ran"

        fixture.run(":extension:jar")
        fixture
            .singleJar("extension/build/libs")
            .entries()
            .filter { it.endsWith(".class") } shouldContainExactlyInAnyOrder
            listOf("fixture/Common.class", "fixture/Items.class", "fixture/Paper.class", "fixture/PaperHook.class")

        fixture.write(
            "extension/src/common/kotlin/fixture/Leak.kt",
            "package fixture\nclass Leak(val library: fixture.itemslibrary.ItemsLibrary)",
        )
        fixture.run(":extension:compileCommonKotlin", expectFailure = true).output shouldContain
            "Unresolved reference 'itemslibrary'"
    }

    test("an extension JAR carries one provider index holding every source part's rows") {
        val fixture = fixture("capability", "extension")
        fixture.writeBuild("capability", capabilityBuild("typewritermc:items"))
        fixture.write("capability/src/main/java/fixture/items/ItemType.java", javaType("fixture.items", "ItemType"))
        fixture.writeBuild("extension", extensionWithCapability("project(\":capability\")"))
        fixture.write("extension/src/common/resources/META-INF/typewriter/generated-providers", "type\tfixture.CommonProvider\tcommon\n")
        fixture.write(
            "extension/src/target/resources/META-INF/typewriter/generated-providers",
            "enginePart\tfixture.TargetProvider\ttarget\n",
        )

        fixture.run(":extension:jar")
        val jar = fixture.singleJar("extension/build/libs")

        jar.entries().count { it == "META-INF/typewriter/generated-providers" } shouldBe 1
        jar
            .text("META-INF/typewriter/generated-providers")
            .orEmpty()
            .lines()
            .filter(String::isNotBlank) shouldContainExactlyInAnyOrder
            listOf("type\tfixture.CommonProvider\tcommon", "enginePart\tfixture.TargetProvider\ttarget")
    }

    test("target relationships reject missing and incorrect manifests") {
        val missing = fixture("plain", "extension")
        missing.writeBuild("plain", javaLibraryBuild())
        missing.write("plain/src/main/java/fixture/Plain.java", javaType("fixture", "Plain"))
        missing.writeBuild("extension", extensionWithCapability("project(\":plain\")"))

        missing.run(":extension:jar", expectFailure = true).output shouldContain
            "does not contain $IMPRINT_MANIFEST_PATH"

        val incorrect = fixture("engine", "extension")
        incorrect.writeBuild(
            "engine",
            """
            plugins { id("com.typewritermc.imprint") }
            typewriter {
                engine {
                    id = "paper"
                    version = "1.0.0"
                    hostApi = "^1"
                }
            }
            """.trimIndent(),
        )
        incorrect.writeBuild("extension", extensionWithCapability("project(\":engine\")"))
        incorrect.writeRuntimeEntrypoints("engine", "fixture.EngineEntrypoint")

        incorrect.run(":extension:jar", expectFailure = true).output shouldContain
            "requires CAPABILITY but paper is ENGINE"
    }

    test("extension source parts reject invalid target combinations") {
        val empty = fixture()
        empty.writeBuild(
            """
            plugins { id("com.typewritermc.imprint") }
            typewriter {
                extension {
                    id = "typewritermc:quests"
                    version = "1.0.0"
                    sourceSet("paper") {}
                }
            }
            """.trimIndent(),
        )
        empty.run("typewriterInfo", expectFailure = true).output shouldContain
            "must target one engine or at least one capability"

        val reserved = fixture()
        reserved.writeBuild(
            """
            plugins { id("com.typewritermc.imprint") }
            typewriter {
                extension {
                    id = "typewritermc:quests"
                    version = "1.0.0"
                    sourceSet("common") {
                        engine("com.example:paper", version = "^1")
                    }
                }
            }
            """.trimIndent(),
        )
        reserved.run("typewriterInfo", expectFailure = true).output shouldContain "common is reserved"
    }

    test("sibling source parts cannot access each other targets") {
        val fixture = fixture("items", "events", "extension")
        fixture.writeBuild("items", capabilityBuild("typewritermc:items"))
        fixture.writeBuild("events", capabilityBuild("typewritermc:events"))
        fixture.write("items/src/main/java/fixture/items/ItemType.java", javaType("fixture.items", "ItemType"))
        fixture.write("events/src/main/java/fixture/events/EventType.java", javaType("fixture.events", "EventType"))
        fixture.writeBuild(
            "extension",
            """
            plugins {
                kotlin("jvm") version "2.4.21"
                id("com.typewritermc.imprint")
            }
            typewriter {
                extension {
                    id = "typewritermc:quests"
                    version = "1.0.0"
                    sourceSet("items") {
                        capabilities { capability(project(":items"), version = "^1") }
                    }
                    sourceSet("events") {
                        capabilities { capability(project(":events"), version = "^1") }
                    }
                }
            }
            """.trimIndent(),
        )
        fixture.write(
            "extension/src/items/kotlin/fixture/Items.kt",
            "package fixture\nclass Items(val event: fixture.events.EventType)",
        )

        fixture.run(":extension:compileItemsKotlin", expectFailure = true).output shouldContain "Unresolved reference"
    }

    test("engine source parts may include capability source parts guaranteed by the engine") {
        val fixture = fixture("minecraft", "paper", "extension")
        fixture.writeBuild("minecraft", capabilityBuild("typewritermc:minecraft"))
        fixture.writeBuild(
            "paper",
            """
            plugins { id("com.typewritermc.imprint") }
            typewriter {
                engine {
                    id = "paper"
                    version = "1.0.0"
                    hostApi = "^1"
                    implements {
                        capability(project(":minecraft"), version = "^1")
                    }
                }
            }
            """.trimIndent(),
        )
        fixture.writeBuild(
            "extension",
            """
            plugins {
                kotlin("jvm") version "2.4.21"
                id("com.typewritermc.imprint")
            }
            typewriter {
                extension {
                    id = "typewritermc:quests"
                    version = "1.0.0"
                    sourceSet("minecraft") {
                        capabilities {
                            capability(project(":minecraft"), version = "^1")
                        }
                    }
                    sourceSet("paper") {
                        engine(project(":paper"), version = "^1")
                        includes("minecraft")
                    }
                }
            }
            """.trimIndent(),
        )
        fixture.writeRuntimeEntrypoints("paper", "fixture.EngineEntrypoint")
        fixture.write(
            "extension/src/minecraft/kotlin/fixture/MinecraftSupport.kt",
            "package fixture\nclass MinecraftSupport",
        )
        fixture.write(
            "extension/src/paper/kotlin/fixture/PaperSupport.kt",
            "package fixture\nclass PaperSupport(val minecraft: MinecraftSupport)",
        )

        fixture.run(":extension:jar")
        val manifest = fixture.singleJar("extension/build/libs").readManifest() as ExtensionManifest

        manifest.sourceParts.single { it.name == "paper" }.includes shouldContainExactly listOf("minecraft")
    }

    test("included capability source parts require a guaranteed capability superset") {
        val fixture = fixture("minecraft", "events", "extension")
        fixture.writeBuild("minecraft", capabilityBuild("typewritermc:minecraft"))
        fixture.writeBuild("events", capabilityBuild("typewritermc:events"))
        fixture.writeBuild(
            "extension",
            """
            plugins { id("com.typewritermc.imprint") }
            typewriter {
                extension {
                    id = "typewritermc:quests"
                    version = "1.0.0"
                    sourceSet("minecraft") {
                        capabilities {
                            capability(project(":minecraft"), version = "^1")
                        }
                    }
                    sourceSet("events") {
                        capabilities {
                            capability(project(":events"), version = "^1")
                        }
                        includes("minecraft")
                    }
                }
            }
            """.trimIndent(),
        )

        fixture.run(":extension:jar", expectFailure = true).output shouldContain
            "does not guarantee capabilities typewritermc:minecraft"
    }

    test("source part inclusion rejects unknown names and cycles") {
        val unknown = fixture()
        unknown.writeBuild(
            """
            plugins { id("com.typewritermc.imprint") }
            typewriter {
                extension {
                    id = "typewritermc:quests"
                    version = "1.0.0"
                    sourceSet("paper") {
                        engine("com.example:paper", version = "^1")
                        includes("missing")
                    }
                }
            }
            """.trimIndent(),
        )
        unknown.run("typewriterInfo", expectFailure = true).output shouldContain
            "includes unknown source set missing"

        val cyclic = fixture()
        cyclic.writeBuild(
            """
            plugins { id("com.typewritermc.imprint") }
            typewriter {
                extension {
                    id = "typewritermc:quests"
                    version = "1.0.0"
                    sourceSet("first") {
                        engine("com.example:paper", version = "^1")
                        includes("second")
                    }
                    sourceSet("second") {
                        engine("com.example:paper", version = "^1")
                        includes("first")
                    }
                }
            }
            """.trimIndent(),
        )
        cyclic.run("typewriterInfo", expectFailure = true).output shouldContain
            "Cyclic extension source set inclusion: first > second > first"
    }

    test("a plugin's API reaches only the parts that use it and the parts that include them") {
        val fixture = fixture("items", "vaultApi", "extension")
        fixture.writeBuild("items", capabilityBuild("typewritermc:items"))
        fixture.writeBuild("vaultApi", javaLibraryBuild())
        fixture.write("vaultApi/src/main/java/fixture/vault/Economy.java", javaType("fixture.vault", "Economy"))
        fixture.writeBuild(
            "extension",
            extensionBuild(
                """
                val vault = plugin("Vault") {
                    api(project(":vaultApi"))
                    version("^1.7")
                }
                sourceSet("vault") {
                    capabilities { capability(project(":items"), version = "^1") }
                    uses(vault)
                }
                sourceSet("vaultQuests") {
                    capabilities { capability(project(":items"), version = "^1") }
                    includes("vault")
                }
                sourceSet("other") {
                    capabilities { capability(project(":items"), version = "^1") }
                }
                """,
                kotlin = true,
            ),
        )
        fixture.write(
            "extension/src/vault/kotlin/fixture/VaultHook.kt",
            "package fixture\nclass VaultHook(val economy: fixture.vault.Economy)",
        )
        fixture.write(
            "extension/src/vaultQuests/kotlin/fixture/VaultQuests.kt",
            "package fixture\nclass VaultQuests(val hook: VaultHook, val economy: fixture.vault.Economy)",
        )
        fixture.write(
            "extension/src/other/kotlin/fixture/Other.kt",
            "package fixture\nclass Other(val economy: fixture.vault.Economy)",
        )

        fixture.run(":extension:compileVaultQuestsKotlin").task(":extension:compileVaultKotlin")?.outcome shouldBe TaskOutcome.SUCCESS
        fixture.run(":extension:compileOtherKotlin", expectFailure = true).output shouldContain "Unresolved reference 'vault'"

        fixture.write("extension/src/other/kotlin/fixture/Other.kt", "package fixture\nclass Other")
        fixture.run(":extension:jar")
        fixture.singleJar("extension/build/libs").entries().contains("fixture/vault/Economy.class") shouldBe false

        fixture.write(
            "extension/src/common/kotlin/fixture/Common.kt",
            "package fixture\nclass Common(val economy: fixture.vault.Economy)",
        )
        fixture.run(":extension:compileCommonKotlin", expectFailure = true).output shouldContain "Unresolved reference 'vault'"
    }

    test("the manifest records each part's plugins, inherited ones included, and the entries its handlers run") {
        val fixture = fixture("items", "extension")
        fixture.writeBuild("items", capabilityBuild("typewritermc:items"))
        fixture.writeBuild(
            "extension",
            extensionBuild(
                """
                val vault = plugin("Vault") { version("^1.7") }
                val placeholders = plugin("PlaceholderAPI") {}
                sourceSet("vault") {
                    capabilities { capability(project(":items"), version = "^1") }
                    uses(vault)
                }
                sourceSet("vaultQuests") {
                    capabilities { capability(project(":items"), version = "^1") }
                    uses(placeholders)
                    includes("vault")
                }
                sourceSet("plain") {
                    capabilities { capability(project(":items"), version = "^1") }
                }
                """,
            ),
        )
        fixture.writeHandledEntries("extension", "common", "{\"give\"}")
        fixture.writeHandledEntries("extension", "vault", "{\"pay\"}", "{\"charge\"}")

        fixture.run(":extension:jar")
        val jar = fixture.singleJar("extension/build/libs")
        val parts = (jar.readManifest() as ExtensionManifest).sourceParts.associateBy { it.name }

        parts.getValue("vault").plugins shouldContainExactly listOf(PluginRequirement("Vault", VersionConstraint("^1.7")))
        parts.getValue("vaultQuests").plugins shouldContainExactly
            listOf(PluginRequirement("PlaceholderAPI"), PluginRequirement("Vault", VersionConstraint("^1.7")))
        parts.getValue("plain").plugins shouldBe emptyList()
        parts.getValue("common").handledEntries shouldContainExactly listOf(EntryTypeId("{\"give\"}"))
        parts.getValue("vault").handledEntries shouldContainExactly listOf(EntryTypeId("{\"charge\"}"), EntryTypeId("{\"pay\"}"))
        parts.getValue("vaultQuests").handledEntries shouldBe emptyList()
        jar.entries().contains(IMPRINT_HANDLED_ENTRIES_PATH) shouldBe false
    }

    test("invalid plugin declarations fail with a message naming the plugin") {
        listOf(
            """plugin("Vault") {}; plugin("Vault") {}""" to "Plugin Vault is declared more than once.",
            """plugin("Vault") { version("one") }""" to "Plugin Vault version is invalid",
            """plugin("Vault/API") {}""" to "Plugin name Vault/API is not a name Paper reports.",
            """
            val vault = plugin("Vault") {}
            sourceSet("paper") { engine("com.example:paper", version = "^1"); uses(vault); uses(vault) }
            """
                to "Extension source set paper uses plugin Vault more than once.",
        ).forEach { (declaration, message) ->
            val fixture = fixture()
            fixture.writeBuild(extensionBuild(declaration))
            fixture.run("typewriterInfo", expectFailure = true).output shouldContain message
        }
    }
}

/** What the manifest of an artifact holds, and what makes it new. */
val ImprintManifestTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("Realm manifest receives platform contributions and the generated runtime entrypoint") {
        val fixture = fixture("platform", "realm")
        fixture.writeBuild("platform", javaLibraryBuild())
        fixture.write(
            "platform/src/main/resources/$IMPRINT_CONTRIBUTIONS_PATH/types/book.cbor",
            "platform book",
        )
        fixture.writeBuild(
            "realm",
            """
            plugins { id("com.typewritermc.imprint") }
            dependencies { imprintPlatformApi(project(":platform")) }
            typewriter {
                realm {
                    id = "typewritermc:realm"
                    version = "1.0.0"
                    hostApi = "^1"
                }
            }
            """.trimIndent(),
        )
        fixture.writeRuntimeEntrypoints("realm", "fixture.RealmEntrypoint")

        fixture.run(":realm:shadowJar")
        val jar = fixture.singleJar("realm/build/libs")
        val manifest = jar.readManifest() as RealmManifest

        manifest.runtimeEntrypointClass shouldBe "fixture.RealmEntrypoint"
        val platformContribution = manifest.contributions.single()
        platformContribution.source.value shouldBe "bundle:platform"
        platformContribution.sourcePart shouldBe "main"
        platformContribution.producer.value shouldBe "types"
        platformContribution.name.value shouldBe "platform/book.cbor"
        platformContribution.payload.decodeToString() shouldBe "platform book"
        jar.entries().contains(IMPRINT_RUNTIME_ENTRYPOINTS_PATH) shouldBe false
    }

    test("hosted manifest generation rejects missing and multiple runtime entrypoints") {
        val missing = fixture("realm")
        missing.writeBuild(
            "realm",
            """
            plugins { id("com.typewritermc.imprint") }
            typewriter {
                realm {
                    id = "typewritermc:realm"
                    version = "1.0.0"
                    hostApi = "^1"
                }
            }
            """.trimIndent(),
        )
        missing.run(":realm:shadowJar", expectFailure = true).output shouldContain
            "must declare exactly one runtime entrypoint, but found 0"

        val multiple = fixture("realm")
        multiple.writeBuild(
            "realm",
            """
            plugins { id("com.typewritermc.imprint") }
            typewriter {
                realm {
                    id = "typewritermc:realm"
                    version = "1.0.0"
                    hostApi = "^1"
                }
            }
            """.trimIndent(),
        )
        multiple.writeRuntimeEntrypoints("realm", "fixture.First", "fixture.Second")

        multiple.run(":realm:shadowJar", expectFailure = true).output shouldContain
            "must declare exactly one runtime entrypoint, but found 2"
    }

    test("a changed requirement constraint rewrites the manifest") {
        val fixture = fixture("base")
        fixture.writeBuild("base", capabilityBuild("typewritermc:base"))
        val build = capabilityBuild("typewritermc:items", requires = "capability(project(\":base\"), version = \"^1\")")
        fixture.writeBuild(build)
        fixture.run("generateImprintManifest")

        fixture.writeBuild(build.replace("^1", "^1.0"))
        fixture.run("generateImprintManifest")

        val manifest = ImprintManifestCodec.decode(fixture.manifestBytes()) as CapabilityManifest
        manifest.directRequirements
            .single()
            .version.expression shouldBe "^1.0"
    }

    test("changed content of a required artifact leaves the manifest bytes unchanged") {
        val fixture = fixture("base")
        fixture.writeBuild("base", capabilityBuild("typewritermc:base"))
        fixture.writeBuild(capabilityBuild("typewritermc:items", requires = "capability(project(\":base\"), version = \"^1\")"))
        fixture.run("generateImprintManifest")
        val original = fixture.manifestBytes()

        fixture.write("base/src/main/resources/content.txt", "changed artifact content")
        fixture.run("generateImprintManifest")

        fixture.manifestBytes().toList() shouldBe original.toList()
    }

    test("platform archive changes invalidate hosted manifest content") {
        val fixture = fixture("platform", "realm")
        fixture.writeBuild("platform", javaLibraryBuild())
        fixture.write(
            "platform/src/main/resources/$IMPRINT_CONTRIBUTIONS_PATH/types/book.cbor",
            "first",
        )
        fixture.writeBuild(
            "realm",
            """
            plugins { id("com.typewritermc.imprint") }
            dependencies { imprintPlatformApi(project(":platform")) }
            typewriter {
                realm {
                    id = "typewritermc:realm"
                    version = "1.0.0"
                    hostApi = "^1"
                }
            }
            """.trimIndent(),
        )
        fixture.writeRuntimeEntrypoints("realm", "fixture.RealmEntrypoint")

        fixture.run(":realm:generateImprintManifest")
        fixture.run(":realm:generateImprintManifest").task(":realm:generateImprintManifest")?.outcome shouldBe
            TaskOutcome.UP_TO_DATE

        fixture.write(
            "platform/src/main/resources/$IMPRINT_CONTRIBUTIONS_PATH/types/book.cbor",
            "second",
        )
        fixture.run(":realm:generateImprintManifest").task(":realm:generateImprintManifest")?.outcome shouldBe
            TaskOutcome.SUCCESS
        val manifest = ImprintManifestCodec.decode(fixture.manifestBytes("realm")) as RealmManifest
        manifest.contributions
            .single()
            .payload
            .decodeToString() shouldBe "second"
    }

    test("equivalent relationship inputs produce identical manifests in different directories") {
        val manifests =
            List(2) {
                val fixture = fixture("base")
                fixture.writeBuild("base", capabilityBuild("typewritermc:base"))
                fixture.writeBuild(
                    capabilityBuild(
                        "typewritermc:items",
                        requires = "capability(project(\":base\"), version = \"^1\")",
                    ),
                )
                fixture.run("generateImprintManifest")
                fixture.manifestBytes().toList()
            }

        manifests[0] shouldBe manifests[1]
    }

    test("source part inclusion changes invalidate the manifest") {
        val fixture = fixture("base")
        fixture.writeBuild("base", capabilityBuild("typewritermc:base"))
        val build =
            """
            plugins { id("com.typewritermc.imprint") }
            typewriter {
                extension {
                    id = "typewritermc:quests"
                    version = "1.0.0"
                    sourceSet("base") {
                        capabilities { capability(project(":base"), version = "^1") }
                    }
                    sourceSet("items") {
                        capabilities { capability(project(":base"), version = "^1") }
                    }
                }
            }
            """.trimIndent()
        fixture.writeBuild(build)
        fixture.run("generateImprintManifest")
        fixture.run("generateImprintManifest").task(":generateImprintManifest")?.outcome shouldBe TaskOutcome.UP_TO_DATE

        fixture.writeBuild(build.replace("sourceSet(\"items\") {", "sourceSet(\"items\") { includes(\"base\")"))
        fixture.run("generateImprintManifest").task(":generateImprintManifest")?.outcome shouldBe TaskOutcome.SUCCESS
        val manifest = ImprintManifestCodec.decode(fixture.manifestBytes()) as ExtensionManifest
        manifest.sourceParts.single { it.name == "items" }.includes shouldContainExactly listOf("base")
    }
}

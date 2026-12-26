package com.typewritermc.engine.runtime

import com.typewritermc.discovery.CatalogAssemblyContext
import com.typewritermc.discovery.OwnedDynamic
import com.typewritermc.discovery.assemble
import com.typewritermc.engine.events.EventEntryDefinition
import com.typewritermc.engine.values.testing.coreContributions
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.library.BookDefinition
import com.typewritermc.types.qualified
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldHaveSize
import io.kotest.matchers.string.shouldContain
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.RuleOrigin
import skirout.editor.v1.type_catalog.TypeDefinitionId
import java.util.logging.Handler
import java.util.logging.LogRecord
import java.util.logging.Logger

/** An engine says at load which registrations it dropped, and why. */
val RegistrationFailuresTest by testSuite {
    /** What an engine logs after loading the core with [providers], registered as if engine core held them. */
    fun logged(vararg providers: DynamicProvider): List<String> {
        val loaded = coreContributions(EXECUTION_CATALOG_KINDS)
        val engineCore = loaded.declarations.first { it.definition.id == EventEntryDefinition.id }.origin
        val added =
            providers.mapIndexed { index, provider ->
                val rule = RuleOrigin(owner = TypeDefinitionId.qualified("test-dynamic", "provider-$index"), ordinal = 0)
                OwnedDynamic(engineCore, rule, provider)
            }
        val messages = mutableListOf<String>()
        val log = Logger.getAnonymousLogger()
        log.useParentHandlers = false
        log.addHandler(
            object : Handler() {
                override fun publish(record: LogRecord) {
                    messages += record.message
                }

                override fun flush() = Unit

                override fun close() = Unit
            },
        )
        loaded
            .copy(dynamics = loaded.dynamics + added)
            .assemble(CatalogAssemblyContext(CatalogGeneration(value = "registration failures")))
            .dynamics
            .reportFailures(log)
        return messages
    }

    test("the core's own registrations are all kept") {
        logged().shouldBeEmpty()
    }

    test("a dropped registration is logged with its provider, its artifact and the reason") {
        val messages = logged(ForeignBeginning)

        messages shouldHaveSize 1
        messages.single() shouldContain "ForeignBeginning"
        messages.single() shouldContain "typewritermc:engine-core"
        messages.single() shouldContain "chain_foreign_type"
    }
}

/** Says a book begins chains, which only the artifact that declares books may. */
private object ForeignBeginning : DynamicProvider {
    override fun Dynamics.register() = begins(BookDefinition.id)
}

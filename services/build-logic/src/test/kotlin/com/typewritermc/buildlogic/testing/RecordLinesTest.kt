package com.typewritermc.buildlogic.testing

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldNotContain
import org.jacoco.core.analysis.Analyzer
import org.jacoco.core.analysis.CoverageBuilder
import org.jacoco.core.analysis.IClassCoverage
import org.jacoco.core.data.ExecutionDataStore

/** The line that calls this. Not private: another class would then call it through a hidden function, which has line 1. */
internal fun here(): Int = Throwable().stackTrace[1].lineNumber

private object MadeOnce {
    val madeAt = here()

    fun calledAt() = here()
}

private class MadeEachTime {
    val madeAt = here()
}

private fun analysed(type: Class<*>): IClassCoverage {
    val covered = CoverageBuilder()
    type.getResourceAsStream("/${type.name.replace('.', '/')}.class").use { bytes ->
        Analyzer(ExecutionDataStore(), covered).analyzeClass(bytes, type.name)
    }
    return covered.classes.single()
}

val RecordLinesTest by testSuite {
    test("a suite that runs an object needs the lines that made its values, and not those of a function it never called") {
        val lines = preparation(analysed(MadeOnce::class.java))

        lines shouldContain MadeOnce.madeAt
        lines shouldNotContain MadeOnce.calledAt()
    }

    test("a class made anew by each suite has nothing that only the first suite runs") {
        MadeEachTime().madeAt
        preparation(analysed(MadeEachTime::class.java)).shouldBeEmpty()
    }
}

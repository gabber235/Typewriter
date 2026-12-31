package com.typewritermc.buildlogic.testing

import com.typewritermc.buildlogic.recorder.RecordedWork
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import java.io.ByteArrayOutputStream

/** A process whose code leaves a letter behind for each line it runs. */
private class Process {
    private var ran = ""
    private val work = RecordedWork { ran.encodeToByteArray().also { ran = "" } }

    fun run(lines: String) {
        ran += lines
    }

    fun suite(body: () -> Unit): Set<Char> {
        val suite = work.beginSuite()
        body()
        work.end(suite)
        return ByteArrayOutputStream().also { work.write(suite, it) }.toString().toSortedSet()
    }

    /** Runs [body] as work whose result other suites may use. */
    fun work(body: () -> Unit): RecordedWork.Work {
        val begun = work.begin()
        body()
        work.end(begun)
        return begun
    }

    fun use(shared: RecordedWork.Work) = work.use(shared)
}

val RecordedWorkTest by testSuite {
    test("a suite holds the lines it ran itself and those that ran while the tests were found") {
        val process = Process()
        process.run("x")

        process.suite { process.run("a") } shouldBe setOf('a', 'x')
        process.suite { process.run("b") } shouldBe setOf('b', 'x')
    }

    test("shared work counts for the suite that ran it and for each later one that uses it") {
        val process = Process()
        lateinit var catalog: RecordedWork.Work

        val first =
            process.suite {
                process.run("a")
                catalog = process.work { process.run("c") }
                process.use(catalog)
                process.run("b")
            }

        first shouldBe setOf('a', 'b', 'c')
        process.suite {
            process.use(catalog)
            process.run("d")
        } shouldBe setOf('c', 'd')
        process.suite { process.run("e") } shouldBe setOf('e')
    }

    test("shared work that uses other shared work brings that along") {
        val process = Process()
        lateinit var types: RecordedWork.Work
        lateinit var functions: RecordedWork.Work
        process.suite { types = process.work { process.run("t") } }
        process.suite {
            functions =
                process.work {
                    process.use(types)
                    process.run("f")
                }
        }

        process.suite { process.use(functions) } shouldBe setOf('f', 't')
    }
}

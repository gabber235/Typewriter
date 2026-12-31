package com.typewritermc.testkit

import java.lang.reflect.Method

/**
 * A value made once for every suite of a test process, such as a catalog that takes seconds to load. Use it instead of
 * `lazy` for anything that outlives a suite: with `-Ptypewriter.record`, the lines that made it count for each suite that
 * uses it, and not only for the first one.
 */
fun <T> sharedBySuites(make: () -> T): Lazy<T> = Recorder.running?.let { RecordedShared(it, make) } ?: lazy(make)

private class RecordedShared<T>(
    private val recorder: Recorder,
    make: () -> T,
) : Lazy<T> {
    private lateinit var work: Any
    private val made =
        lazy {
            work = recorder.begin()
            try {
                make()
            } finally {
                recorder.end(work)
            }
        }

    override val value: T get() = made.value.also { recorder.use(work) }

    override fun isInitialized() = made.isInitialized()
}

/** The `RecordedWork` of build-logic, which only a process that records has on its classpath. */
private class Recorder(
    private val recorded: Any,
) {
    private val begin = method("begin")
    private val end = method("end")
    private val use = method("use")

    fun begin(): Any = begin.invoke(recorded)

    fun end(work: Any) {
        end.invoke(recorded, work)
    }

    fun use(work: Any) {
        use.invoke(recorded, work)
    }

    private fun method(name: String): Method = recorded.javaClass.methods.single { it.name == name }

    companion object {
        val running: Recorder? =
            System.getProperty("typewriter.record.into")?.let {
                Recorder(Class.forName("com.typewritermc.buildlogic.recorder.SuiteRecorder").getField("WORK").get(null))
            }
    }
}

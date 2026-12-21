package com.typewritermc.stored

context(tx: WriteContext)
fun <T : Any> Settable<T>.get(): T? = tx.read(this)

context(tx: WriteContext)
fun <T : Any> Settable<T>.set(value: T) = tx.set(this, value)

context(tx: WriteContext)
fun Settable<*>.clear() = tx.clear(this)

context(_: WriteContext)
fun <T : Any> Settable<T>.setIfAbsent(value: T) {
    if (get() == null) set(value)
}

context(_: WriteContext)
fun <T : Comparable<T>> Settable<T>.lowerTo(value: T) = set(minOf(get() ?: value, value))

context(_: WriteContext)
fun <T : Comparable<T>> Settable<T>.raiseTo(value: T) = set(maxOf(get() ?: value, value))

context(_: WriteContext)
operator fun Settable<Int>.plusAssign(amount: Int) = set((get() ?: 0) + amount)

context(_: WriteContext)
operator fun Settable<Int>.minusAssign(amount: Int) = set((get() ?: 0) - amount)

context(_: WriteContext)
operator fun Settable<Int>.timesAssign(amount: Int) = set((get() ?: 0) * amount)

context(_: WriteContext)
operator fun Settable<Long>.plusAssign(amount: Long) = set((get() ?: 0L) + amount)

context(_: WriteContext)
operator fun Settable<Long>.minusAssign(amount: Long) = set((get() ?: 0L) - amount)

context(_: WriteContext)
operator fun Settable<Long>.timesAssign(amount: Long) = set((get() ?: 0L) * amount)

context(_: WriteContext)
operator fun Settable<Double>.plusAssign(amount: Double) = set((get() ?: 0.0) + amount)

context(_: WriteContext)
operator fun Settable<Double>.minusAssign(amount: Double) = set((get() ?: 0.0) - amount)

context(_: WriteContext)
operator fun Settable<Double>.timesAssign(amount: Double) = set((get() ?: 0.0) * amount)

context(_: WriteContext)
operator fun Settable<Float>.plusAssign(amount: Float) = set((get() ?: 0f) + amount)

context(_: WriteContext)
operator fun Settable<Float>.minusAssign(amount: Float) = set((get() ?: 0f) - amount)

context(_: WriteContext)
operator fun Settable<Float>.timesAssign(amount: Float) = set((get() ?: 0f) * amount)

@JvmName("appendList")
context(_: WriteContext)
fun <T> Settable<List<T>>.append(item: T) = set((get().orEmpty()) + item)

@JvmName("removeList")
context(_: WriteContext)
fun <T> Settable<List<T>>.remove(item: T) = get()?.let { set(it - item) } ?: Unit

@JvmName("addAllList")
context(_: WriteContext)
fun <T> Settable<List<T>>.addAll(items: Collection<T>) = set((get().orEmpty()) + items)

@JvmName("removeAllList")
context(_: WriteContext)
fun <T> Settable<List<T>>.removeAll(items: Collection<T>) = get()?.let { set(it - items.toSet()) } ?: Unit

@JvmName("appendSet")
context(_: WriteContext)
fun <T> Settable<Set<T>>.append(item: T) = set((get().orEmpty()) + item)

@JvmName("removeSet")
context(_: WriteContext)
fun <T> Settable<Set<T>>.remove(item: T) = get()?.let { set(it - item) } ?: Unit

@JvmName("addAllSet")
context(_: WriteContext)
fun <T> Settable<Set<T>>.addAll(items: Collection<T>) = set((get().orEmpty()) + items)

@JvmName("removeAllSet")
context(_: WriteContext)
fun <T> Settable<Set<T>>.removeAll(items: Collection<T>) = get()?.let { set(it - items.toSet()) } ?: Unit

context(_: WriteContext)
fun <K, V> Settable<Map<K, V>>.put(
    key: K,
    value: V,
) = set(get().orEmpty() + (key to value))

context(_: WriteContext)
fun <K, V> Settable<Map<K, V>>.remove(key: K) {
    get()?.let { set(it - key) }
}

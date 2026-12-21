package com.typewritermc.authoring

import com.typewritermc.types.StandardTypes
import com.typewritermc.types.floatScalar
import com.typewritermc.types.integerScalar
import com.typewritermc.types.nullable
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.FloatWidth
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import java.math.BigDecimal
import kotlin.time.Duration
import kotlin.time.Instant

/** Type arguments for Kotlin values without their own generated definition. */
object TypeArguments {
    private class Argument<T>(
        override val typeUse: TypeUse,
    ) : TypeArgument<T>

    private fun <T> scalar(kind: ScalarKind): TypeArgument<T> = Argument(kind.use)

    val text = scalar<String>(ScalarKind.TEXT)
    val boolean = scalar<Boolean>(ScalarKind.BOOLEAN)
    val bytes = scalar<ByteArray>(ScalarKind.BYTES)
    val byte = scalar<Byte>(integerScalar(IntegerWidth.SIGNED_EIGHT))
    val short = scalar<Short>(integerScalar(IntegerWidth.SIGNED_SIXTEEN))
    val int = scalar<Int>(integerScalar(IntegerWidth.SIGNED_THIRTY_TWO))
    val long = scalar<Long>(integerScalar(IntegerWidth.SIGNED_SIXTY_FOUR))
    val uByte = scalar<UByte>(integerScalar(IntegerWidth.UNSIGNED_EIGHT))
    val uShort = scalar<UShort>(integerScalar(IntegerWidth.UNSIGNED_SIXTEEN))
    val uInt = scalar<UInt>(integerScalar(IntegerWidth.UNSIGNED_THIRTY_TWO))
    val uLong = scalar<ULong>(integerScalar(IntegerWidth.UNSIGNED_SIXTY_FOUR))
    val float = scalar<Float>(floatScalar(FloatWidth.THIRTY_TWO))
    val double = scalar<Double>(floatScalar(FloatWidth.SIXTY_FOUR))
    val decimal = scalar<BigDecimal>(ScalarKind.DECIMAL)
    val instant = scalar<Instant>(ScalarKind.TIMESTAMP)
    val duration = scalar<Duration>(ScalarKind.DURATION)
    val unit = scalar<Unit>(ScalarKind.UNIT)
    val intRange: TypeArgument<IntRange> = Argument(StandardTypes.intRange.use())

    fun <T : Any> nullable(value: TypeArgument<T>): TypeArgument<T?> = Argument(value.typeUse.nullable())

    fun <T> list(item: TypeArgument<T>): TypeArgument<List<T>> = Argument(StandardTypes.list.use(listOf(item.typeUse)))

    fun <T> set(item: TypeArgument<T>): TypeArgument<Set<T>> = Argument(StandardTypes.set.use(listOf(item.typeUse)))

    fun <K, V> map(
        key: TypeArgument<K>,
        value: TypeArgument<V>,
    ): TypeArgument<Map<K, V>> = Argument(StandardTypes.map.use(listOf(key.typeUse, value.typeUse)))
}

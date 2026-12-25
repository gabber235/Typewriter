package com.typewritermc.formula

import java.nio.ByteBuffer
import java.security.MessageDigest
import java.util.HexFormat
import kotlin.random.Random

/**
 * The random stream of whatever [identity] names, such as one write or one field. The same names give the same numbers on
 * every host and after a restart, and other names give unrelated ones. Anyone who knows the names can work the numbers
 * out, so it is not for secrets.
 */
fun stableRandom(vararg identity: String): Random = SplitMix(ByteBuffer.wrap(digestOf(identity)).getLong())

/** One short name for whatever [identity] names, made as [stableRandom] is: the same names always give the same one. */
fun stableId(vararg identity: String): String = HexFormat.of().formatHex(digestOf(identity), 0, ID_BYTES)

private fun digestOf(identity: Array<out String>): ByteArray {
    val digest = MessageDigest.getInstance("SHA-256")
    identity.forEach { part ->
        val bytes = part.toByteArray()
        // The length keeps ("ab", "c") and ("a", "bc") apart.
        digest.update(ByteBuffer.allocate(Int.SIZE_BYTES).putInt(bytes.size).array())
        digest.update(bytes)
    }
    return digest.digest()
}

private const val ID_BYTES = 16

/** SplitMix64, whose bits are fixed by its definition. The generators Kotlin and Java seed may change with their version. */
private class SplitMix(
    private var state: Long,
) : Random() {
    override fun nextBits(bitCount: Int): Int = if (bitCount == 0) 0 else (next() ushr (Long.SIZE_BITS - bitCount)).toInt()

    private fun next(): Long {
        state += GAMMA
        var mixed = state
        mixed = (mixed xor (mixed ushr 30)) * FIRST_MIX
        mixed = (mixed xor (mixed ushr 27)) * SECOND_MIX
        return mixed xor (mixed ushr 31)
    }

    private companion object {
        const val GAMMA = -0x61c8864680b583ebL
        const val FIRST_MIX = -0x40a7b892e31b1a47L
        const val SECOND_MIX = -0x6b2fb644ecceee15L
    }
}

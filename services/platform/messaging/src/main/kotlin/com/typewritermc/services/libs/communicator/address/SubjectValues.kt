package com.typewritermc.services.libs.communicator.address

import java.util.Base64

/** Encodes a free value as one canonical NATS token. Scope identities retain their own validation. */
fun encodeSubjectToken(value: String): String {
    require(value.isNotEmpty()) { "A subject parameter cannot be empty" }
    return "v" + Base64.getUrlEncoder().withoutPadding().encodeToString(value.encodeToByteArray(throwOnInvalidSequence = true))
}

/**
 * Decodes only canonical tokens, so alternate spellings cannot address a second inbox for the same value. Every token
 * [encodeSubjectToken] cannot have made fails with [InvalidSubjectToken].
 */
fun decodeSubjectToken(token: String): String {
    if (!token.startsWith("v")) throw InvalidSubjectToken()
    val value = decodeText(token.drop(1))
    if (value.isEmpty() || encodeSubjectToken(value) != token) throw InvalidSubjectToken()
    return value
}

/** A received token that encodes no value. The sender chose it, so it says nothing about the code that reads it. */
class InvalidSubjectToken(
    cause: Throwable? = null,
) : IllegalArgumentException("Invalid subject parameter encoding", cause)

private fun decodeText(encoded: String): String =
    try {
        Base64.getUrlDecoder().decode(encoded).decodeToString(throwOnInvalidSequence = true)
    } catch (failure: IllegalArgumentException) {
        throw InvalidSubjectToken(failure)
    } catch (failure: CharacterCodingException) {
        throw InvalidSubjectToken(failure)
    }

package com.typewritermc.services.libs.communicator.address

import java.util.Base64

/** Encodes a free value as one canonical NATS token. Scope identities retain their own validation. */
fun encodeSubjectToken(value: String): String {
    require(value.isNotEmpty()) { "A subject parameter cannot be empty" }
    return "v" + Base64.getUrlEncoder().withoutPadding().encodeToString(value.encodeToByteArray(throwOnInvalidSequence = true))
}

/** Decodes only canonical tokens, so alternate spellings cannot address a second inbox for the same value. */
fun decodeSubjectToken(token: String): String {
    require(token.startsWith("v")) { "Invalid subject parameter encoding" }
    val value = Base64.getUrlDecoder().decode(token.drop(1)).decodeToString(throwOnInvalidSequence = true)
    require(encodeSubjectToken(value) == token) { "Noncanonical subject parameter encoding" }
    return value
}

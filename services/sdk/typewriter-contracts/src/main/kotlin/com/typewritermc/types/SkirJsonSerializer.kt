package com.typewritermc.types

import build.skir.JsonFlavor
import build.skir.Serializer
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerializationException
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonEncoder

/** Stores a value of a contract, inside a type an author writes, as the readable Skir JSON that [serializer] gives it. */
@OptIn(ExperimentalSerializationApi::class)
internal abstract class SkirJsonSerializer<T>(
    private val name: String,
    private val serializer: Serializer<T>,
) : KSerializer<T> {
    override val descriptor: SerialDescriptor = SerialDescriptor(name, JsonElement.serializer().descriptor)

    /** Returns [value], or throws when it is not one this contract allows. */
    protected open fun check(value: T): T = value

    override fun serialize(
        encoder: Encoder,
        value: T,
    ) {
        val json = serializer.toJson(value, JsonFlavor.READABLE)
        if (encoder is JsonEncoder) encoder.encodeJsonElement(json) else encoder.encodeString(json.toString())
    }

    override fun deserialize(decoder: Decoder): T {
        val json = if (decoder is JsonDecoder) decoder.decodeJsonElement() else Json.parseToJsonElement(decoder.decodeString())
        return runCatching { check(serializer.fromJson(json)) }
            .getOrElse { throw SerializationException("Stored $name is invalid.", it) }
    }
}

@file:JvmName("SkirEnums")

package com.typewritermc.playtest.wire

import build.skir.reflection.EnumDescriptor

/** The name the wire declares [value]'s variant under, such as `left_shift`. */
fun <E> variantName(
    descriptor: EnumDescriptor.Reflective<E>,
    value: E,
): String = descriptor.getVariant(value).name

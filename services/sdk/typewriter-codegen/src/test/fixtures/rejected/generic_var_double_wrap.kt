package fixture

import com.typewritermc.authoring.Writes
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Var
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "f0000000000000000000000000000a14")
data class Box<T>(val payload: Var<T, DefinitionScope>)

fun Writes<Box<Any?>>.invalid(value: Var<Int, DefinitionScope>) {
    payload(value) // error: Argument type mismatch: actual type is 'Var<Int, DefinitionScope>', but 'Var<Any?, DefinitionScope>' was expected.
}

@TypewriterType(id = "f0000000000000000000000000000a18")
data class OptionalBox<T : Any>(val optionalPayload: Var<T?, DefinitionScope>)

fun Writes<OptionalBox<Any>>.invalidNullable(value: Var<Int, DefinitionScope>) {
    optionalPayload(value) // error: Argument type mismatch: actual type is 'Var<Int, DefinitionScope>', but 'Var<Any?, DefinitionScope>' was expected.
}

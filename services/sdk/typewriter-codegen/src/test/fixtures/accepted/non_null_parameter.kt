package fixture

import com.typewritermc.types.TypewriterType

// A type parameter bound to `Any` keeps that bound in every generated declaration, so generated code that applies the
// type to its own parameter stays within the bound.
@TypewriterType(id = "a0000000000000000000000000000971")
data class Boxed<T : Any>(
    val item: T,
)

fun main() {
    check(BoxedDefinition.declaration.parameters.single().name == "T") { BoxedDefinition.declaration.parameters.toString() }
}

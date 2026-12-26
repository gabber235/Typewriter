package fixture

import com.typewritermc.formula.ContentReferences
import com.typewritermc.formula.Produces
import com.typewritermc.types.Ref
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000996")
data class Chosen(val index: Int)

/** Has the name of another output, so a formula could not tell them apart. */
object Other {
    @TypewriterType(id = "a0000000000000000000000000000997")
    data class Chosen(val name: String)
}

@TypewriterType(id = "a0000000000000000000000000000998")
data class Repeated(
    @Produces(Chosen::class, optional = [Chosen::class]) val next: Set<Ref<ContentReferences.Source, Resource>> = emptySet(), // error: These links produce chosen twice.
) : Resource

@TypewriterType(id = "a0000000000000000000000000000999")
data class Conflicting(
    @Produces(Chosen::class) val next: Set<Ref<ContentReferences.Source, Resource>> = emptySet(),
    @Produces(Other.Chosen::class) val last: Set<Ref<ContentReferences.Source, Resource>> = emptySet(), // error: The output chosen is fixture.Chosen on other links and fixture.Other.Chosen here.
) : Resource

@TypewriterType(id = "a000000000000000000000000000099a")
data class Unlinked(
    @Produces(Chosen::class) val title: String = "", // error: Only a link field of a resource type produces outputs.
) : Resource

@TypewriterType(id = "a000000000000000000000000000099b")
data class Undeclared(
    @Produces(String::class) val next: Set<Ref<ContentReferences.Source, Resource>> = emptySet(), // error: An output must be a @TypewriterType class without type parameters.
) : Resource

package fixture

import com.typewritermc.types.One
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000030")
data class NestedSource(
    val targets: List<List<Ref<NestedShape.Source, NestedTarget>>>, // error: Relation endpoint fixture.NestedShape.Source forbids a collection on its containing field path.
) : Resource

@TypewriterType(id = "a0000000000000000000000000000031")
data class NestedTarget(
    val name: String,
) : Resource

@ReferenceContract("a0000000000000000000000000000032")
interface NestedShapeContract {
    interface Source : One<NestedSource>

    interface Target : One<NestedTarget>
}


// generated error: NestedShape.kt: Unresolved reference 'NestedSourceDefinition'.

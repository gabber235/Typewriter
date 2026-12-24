package fixture

import com.typewritermc.formula.ContentReferences
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.types.Many
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterType

// Its definition and the endpoint it names are both generated in this compilation, in different rounds.
interface Place : Resource {
    val children: Set<Ref<PlaceTree.Parent, Place>>
}

@TypewriterType(id = "a0000000000000000000000000000a41")
data class Town(
    override val children: Set<Ref<PlaceTree.Parent, Place>>,
) : Place

@ReferenceContract("fixture.place.tree")
interface PlaceTreeContract {
    interface Parent : Many<Place>

    interface Child : Many<Place>
}

@TypewriterFormulaProvider
object Places {
    fun Ref<ContentReferences.Source, Place>.isSame(other: Ref<ContentReferences.Source, Place>): Boolean = target == other.target
}

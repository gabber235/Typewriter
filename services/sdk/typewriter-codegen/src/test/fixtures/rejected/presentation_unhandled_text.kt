package fixture

import com.typewritermc.discovery.Authoring
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000092")
data class ComputedView(
    val name: String,
) : Resource

object ComputedViewEditor : Authoring {
    val inspector = ComputedViewDefinition.presentation {
        text(expressions.name) // error: but 'Expr<String, Handled>' was expected.
    }
}

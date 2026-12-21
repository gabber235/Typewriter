package fixture

import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.label
import com.typewritermc.expression.literal
import com.typewritermc.expression.orElse
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000093")
data class FallbackView(
    val repeat: Boolean,
    val name: String,
) : Resource

object FallbackViewEditor : Authoring {
    val inspector = FallbackViewDefinition.presentation {
        showIf(condition = { repeat.orElse(literal(false)) }) {
            text(expressions.name.orElse(literal("Unnamed")))
        }
        text(appearance.label)
    }
}

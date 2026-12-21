package fixture

import com.typewritermc.discovery.Authoring
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000091")
data class ConditionalView(
    val repeat: Boolean,
    val name: String,
) : Resource

object ConditionalViewEditor : Authoring {
    val inspector = ConditionalViewDefinition.presentation {
        showIf(condition = { repeat }) { // error: Return type mismatch: expected 'Expr<Boolean, Handled>', actual 'Expr<Boolean, MayBeMissing>'.
            name { textInput() }
        }
    }
}

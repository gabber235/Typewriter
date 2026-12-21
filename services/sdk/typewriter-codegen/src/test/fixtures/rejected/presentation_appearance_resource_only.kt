package fixture

import com.typewritermc.discovery.Authoring
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a00000000000000000000000000000b1")
data class PlainValue(
    val name: String,
)

object PlainValueEditor : Authoring {
    val inspector = PlainValueDefinition.presentation {
        appearance // error: Unresolved reference 'appearance'.
    }
}

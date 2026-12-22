package fixture

import com.typewritermc.discovery.Authoring
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.Resource

@TypewriterType(id = "a00000000000000000000000000000a2")
data class TypedControl(val count: Int) : Resource

object Inspector : Authoring {
    val inspector = TypedControlDefinition.presentation {
        count { textInput() } // error: Unresolved reference 'textInput'.
    }
}

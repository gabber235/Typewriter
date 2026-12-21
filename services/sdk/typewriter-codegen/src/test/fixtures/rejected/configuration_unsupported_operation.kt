package fixture

import com.typewritermc.discovery.Authoring
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a00000000000000000000000000000a1")
data class TypedConfiguration(val title: String)

object Configuration : Authoring {
    val typedConfigurationRules = TypedConfigurationDefinition.rules {
        title { positive() } // error: Unresolved reference 'positive'.
    }
}

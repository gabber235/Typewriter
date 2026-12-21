package fixture

import com.typewritermc.configuration.default
import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.library.BookDefinition
import com.typewritermc.types.Icon

object BookSources : Authoring {
    val rules = BookDefinition.rules {
        title { initialize { "Untitled" } }
        condition { default(true) }
        icon { default(Icon.Iconify("material-symbols:book")) }
    }
}

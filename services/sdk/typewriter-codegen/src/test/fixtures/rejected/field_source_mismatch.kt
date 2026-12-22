package fixture

import com.typewritermc.configuration.default
import com.typewritermc.discovery.Authoring
import com.typewritermc.formula.Var
import com.typewritermc.library.BookContext
import com.typewritermc.library.BookDefinition

object InvalidSources : Authoring {
    val rules = BookDefinition.rules {
        condition { default(Var.Value<String, BookContext>("no")) } // error: No context argument for 'slot: FieldSource<T>' found.
    }
}

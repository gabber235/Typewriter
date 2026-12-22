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

fun com.typewritermc.formula.BindBuilder.declareTitle() {
    field(
        "title",
        skirout.editor.v1.type_catalog.TypeUse.ScalarWrapper(skirout.editor.v1.type_catalog.ScalarKind.TEXT),
        fallback = skirout.editor.v1.type_catalog.DataValue.StringValueWrapper("Untitled"),
    )
}

package fixture

import com.typewritermc.discovery.Authoring
import com.typewritermc.library.BookDefinition
import com.typewritermc.presentation.PresentationReference

interface LibraryAuthoring : Authoring

class Unbound : LibraryAuthoring // error: Declare authoring contributions on an object.

object Bad : LibraryAuthoring {
    var mutable = BookDefinition.rules {} // error: Use a stored val for a contribution.
    val computed get() = BookDefinition.presentation {} // error: Use a stored val for a contribution.
    val delayed by lazy { BookDefinition.rules {} } // error: Use a stored val for a contribution.
    private val hidden = BookDefinition.presentation {} // error: A contribution must be visible to its generated provider.
    val widened: PresentationReference = BookDefinition.presentation {} // error: Keep the inferred type of a rules, presentation or configuration declaration.
    val provider: com.typewritermc.configuration.ConfigurationProvider = BookDefinition.rules {} // error: Keep the inferred type of a rules, presentation or configuration declaration.
    val optional: com.typewritermc.discovery.ViewBlock? = BookDefinition.presentation {} // error: Keep the inferred type of a rules, presentation or configuration declaration.
    val nested = listOf(BookDefinition.presentation {}) // error: Keep the inferred type of a rules, presentation or configuration declaration.
}

val outside = BookDefinition.rules {} // error: Declare authoring contributions on an Authoring object.

object Unmarked {
    val orphan = BookDefinition.presentation {} // error: Declare authoring contributions on an Authoring object.
}

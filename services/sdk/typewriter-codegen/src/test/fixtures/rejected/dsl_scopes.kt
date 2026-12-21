package fixture

import com.typewritermc.discovery.Authoring
import com.typewritermc.operations.PreparedOperation
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000561")
data class Counter(
    val count: Int = 0,
    val start: Int = 0,
    val end: Int = 0,
) : Resource

object CounterInspector : Authoring {
    val inspector = CounterDefinition.presentation {
        count {
            numericInput {
                label("Count") // error: cannot be called in this context with an implicit receiver.
            }
        }
    }
}

object CounterRules : Authoring {
    val counterRules = CounterDefinition.rules {
        start {
            end { } // error: cannot be called in this context with an implicit receiver.
        }
    }
}

object Reset : CounterOperation<Unit> {
    override fun CounterOperationSpec<Unit>.declare(): PreparedOperation {
        appearance {
            singleSubject() // error: cannot be called in this context with an implicit receiver.
        }
        return prepare { }
    }
}

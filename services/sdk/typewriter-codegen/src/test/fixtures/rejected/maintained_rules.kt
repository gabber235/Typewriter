package fixture

import com.typewritermc.events.Rule
import com.typewritermc.stored.Stored
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000884")
data class Balance(val amount: Int) : Stored

@Rule
fun Balance.synchronous(): Balance = this // error: A maintained rule must be a visible top level suspend function.

@Rule
suspend fun Balance.noResult() {} // error: A maintained rule returns a value with a result policy.

@Rule
suspend fun Balance.variadic(vararg amount: Int): Balance = this // error: A maintained rule input cannot be vararg.

@Rule
suspend fun Balance.overload(amount: Int): Balance = this

@Rule
suspend fun Balance.overload(amount: String): Balance = this // error: Maintained rule overloads must have distinct names.

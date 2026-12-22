package fixture

import com.typewritermc.stored.Key
import com.typewritermc.stored.Stored
import com.typewritermc.stored.Transaction
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000872")
data class BadKey(
    @Key val owner: String, // error: A stored key must be an identity or a set of identities.
    val amount: Int,
) : Stored

@Transaction
fun unscoped() {} // error: A transaction requires one WriteContext or GuardedTransaction context parameter.

@Transaction
context(tx: com.typewritermc.stored.WriteContext)
fun transfer(amount: Int) {}

@Transaction
context(tx: com.typewritermc.stored.WriteContext)
fun transfer(amount: Long) {} // error: Transaction names must be unique within a package.

@Transaction
context(tx: com.typewritermc.stored.WriteContext)
fun spread(vararg amounts: Int) {} // error: A transaction must have fixed inputs without varargs.

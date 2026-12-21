package fixture

import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Key
import com.typewritermc.stored.Stored
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteContext
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000871")
data class Coins(@Key val owner: Protagonist, val amount: Int) : Stored

@Transaction
context(tx: WriteContext)
fun credit(owner: Protagonist, amount: Int) {
    val balance = coins(owner)
    tx.set(balance, Coins(owner, (tx.read(balance)?.amount ?: 0) + amount))
}

@Transaction
context(tx: GuardedTransaction)
fun pay(owner: Protagonist, price: Int) {
    tx.require((tx.read(coins(owner))?.amount ?: 0) >= price, "Not enough coins")
    credit(owner, -price)
}

fun main(args: Array<String>) {
    val player = Protagonist(PrincipalId("minecraft", "alex"))
    val shape = CoinsStoredShape()
    check(shape.address(shape.keys(Coins(player, 3))) == coins(player).place)
    val credit: Write = Credit(player, 8)
    val pay: GuardedWrite = Pay(player, 5)
    val ledger = com.typewritermc.stored.WriteEvaluation(emptyMap())
    ledger.evaluate(credit)
    ledger.evaluate(pay)
    check(ledger.read(coins(player)) == Coins(player, 3))
    check(ledger.evaluate(pay).refusal?.message == "Not enough coins")
    check(ledger.read(coins(player)) == Coins(player, 3))
}

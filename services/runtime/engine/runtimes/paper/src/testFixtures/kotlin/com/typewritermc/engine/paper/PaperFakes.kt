package com.typewritermc.engine.paper

import org.bukkit.Server
import org.bukkit.block.Block
import org.bukkit.entity.Player
import org.bukkit.plugin.Plugin
import java.lang.reflect.Proxy
import java.time.Instant
import java.util.UUID

/** The player [uuid], logged in at [lastLogin]: it answers its UUID and its login instant, and nothing else. */
fun loggedIn(
    uuid: UUID,
    lastLogin: Instant,
): Player = answering("player $uuid", mapOf("getUniqueId" to uuid, "getLastLogin" to lastLogin.toEpochMilli()))

/** A plugin that answers nothing, for code that holds a plugin but does not call it. */
fun silentPlugin(): Plugin = answering("silent plugin", mapOf())

/** A server that answers nothing, for code that holds a server but does not ask it yet. */
fun silentServer(): Server = answering("silent server", mapOf())

/** A block that answers nothing, for an event that is about some block. */
fun silentBlock(): Block = answering("silent block", mapOf())

/** A [T] named [name] that answers each method in [answers] by name with its value, and fails any other call. */
private inline fun <reified T> answering(
    name: String,
    answers: Map<String, Any>,
): T =
    standIn(name) { method, _ ->
        if (method !in answers) throw UnsupportedOperationException("$name answers no $method")
        answers.getValue(method)
    }

/** A [T] named [name], equal to itself only, for which [answer] gives what a method called by name returns. */
inline fun <reified T> standIn(
    name: String,
    crossinline answer: (method: String, arguments: Array<out Any?>) -> Any?,
): T =
    Proxy.newProxyInstance(T::class.java.classLoader, arrayOf(T::class.java)) { proxy, method, arguments ->
        when (method.name) {
            "toString" -> name
            "hashCode" -> System.identityHashCode(proxy)
            "equals" -> proxy === arguments.single()
            else -> answer(method.name, arguments.orEmpty())
        }
    } as T

package com.typewritermc.loader.api.work.testing

import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkSubject

/** A Minecraft player's subject, as Typewriter names its protagonist. */
fun minecraftSubject(uuid: String) = WorkSubject("minecraft", uuid)

/**
 * What runs in this host now, each item as its name and its subjects (null: every subject), as a drain names it. A
 * test looks while it holds the operation it counts.
 */
val InFlightWork.running: Set<Pair<String, Set<WorkSubject>?>> get() = items.mapTo(mutableSetOf()) { it.name to it.subjects }

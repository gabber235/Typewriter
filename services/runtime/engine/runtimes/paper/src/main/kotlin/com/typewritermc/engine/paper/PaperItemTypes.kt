package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.server.ItemReport
import com.typewritermc.engine.minecraft.server.ReportItems
import com.typewritermc.engine.minecraft.server.reportedBy
import com.typewritermc.engine.paper.item.PaperItems
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Reporter
import kotlinx.coroutines.flow.Flow
import org.bukkit.Registry
import org.bukkit.plugin.Plugin

/** Reports the item types of this Paper with what each has by itself, and again when a reload changed any of that. */
class PaperItemTypes(
    private val paper: PaperEvents,
    private val plugin: Plugin,
    private val items: PaperItems,
) : Reporter<ItemReport> {
    override fun reports(engine: Engine): Flow<ItemReport> =
        paper.afterEachReload("item type") {
            val types =
                plugin.readEach(ITEMS_A_TICK, { Registry.ITEM }) {
                    val type = ItemType(it.key().asString())
                    type to items.defaultsOf(type)
                }
            types.toMap().reportedBy(engine)
        }

    override fun write(
        report: ItemReport,
        run: String,
    ): GuardedWrite = ReportItems(report, run)

    private companion object {
        /** Few, since the server saves an item many times to tell its defaults. */
        const val ITEMS_A_TICK = 5
    }
}

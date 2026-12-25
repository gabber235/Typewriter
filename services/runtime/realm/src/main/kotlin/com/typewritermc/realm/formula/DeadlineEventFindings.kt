package com.typewritermc.realm.formula

import com.typewritermc.events.DeadlineLinks
import com.typewritermc.events.DeadlineSubscriberFields
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.linksAtEnd
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What is wrong with how the entry [resource] waits for a moment in a variable: a deadline that reads more than the value
 * it belongs to, which could move without that value changing, and a variable no player stands for or everyone shares
 * while its changes need a player. Read through [EntryFindings], which asks only an entry that can wait for a variable.
 */
internal data class DeadlineEventFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> =
        buildList {
            val deadline = DeadlineSubscriberFields.deadline.path.on(resource)
            for (site in reads.read(FormulasOf(resource)).filter { it.holder == deadline }) {
                readsBeyondContent(reads.read(CheckFormula(site.at))).forEach {
                    add(ContentFinding(DEADLINE_READS, "A deadline can only read `value`, not $it.", site.at))
                }
            }
            val variable = linksAtEnd(resource, DeadlineLinks.id, TraversalDirection.FORWARD).singleOrNull()?.second ?: return@buildList
            val runs = listOf(DeadlineSubscriberFields.changes.path)
            addAll(playerFindings(resource, variable, DeadlineSubscriberFields.variable.path, runs))
        }
}

private const val DEADLINE_READS = "deadline_reads_more"

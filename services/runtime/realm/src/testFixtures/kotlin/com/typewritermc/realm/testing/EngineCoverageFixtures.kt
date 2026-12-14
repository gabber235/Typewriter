package com.typewritermc.realm.testing

import com.typewritermc.imprint.EntryTypeId
import com.typewritermc.loader.api.EngineCoverage
import com.typewritermc.types.canonicalText
import skirout.editor.v1.authoring.AuthoringState
import skirout.editor.v1.checking.FindingStatus
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.kernel.v1.resource_id.ResourceId

/**
 * Reports what the Realm's engines run, as the Realm's host does after a rollout pass: each entry type of [unrun] runs
 * on no engine and needs what it lists; every other entry type runs. Returns once the Realm installed it.
 */
suspend fun RealmFixture.cover(vararg unrun: Pair<TypeDefinitionId, List<String>>): Unit =
    owner.cover(EngineCoverage(unrun.associate { (type, needs) -> EntryTypeId(type.canonicalText) to needs }))

/** The messages of the warnings on [resource] once the checks settled. */
suspend fun RealmFixture.warningsOn(resource: ResourceId): List<String> {
    settle()
    return checks
        .findings()
        .flatMap { it.findings }
        .filter { it.primary?.resource == resource && it.severity == DiagnosticSeverity.WARNING }
        .map { it.message }
}

/** The status this reply gives each finding set that holds a finding of [code], in order. */
fun AuthoringState.statusesOf(code: String): List<FindingStatus> =
    findings.filter { set -> set.findings.any { it.code == code } }.map { it.status }

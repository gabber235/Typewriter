package com.typewritermc.authoring

import com.typewritermc.discovery.Authoring
import com.typewritermc.types.DeletionPolicy
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Owning
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.RelationDeletePolicy
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterType
import skirout.editor.v1.catalog.PresentationRole

/**
 * The realm root: the only resource without an owner.
 *
 * Every realm holds exactly one root, created by the realm on start, and every other resource reaches it through its
 * owner chain. The root owns one instance of every concrete [RealmSection] type; [sections] is read only for
 * presentations and authors, because the realm alone creates sections and never removes them.
 */
@TypewriterType(id = "7a2c4c007a8f40e4a7b2c5e452b9e00b")
@TypewriterDisplay(
    name = "Realm",
    description = "Groups the main sections, including books, tags and settings.",
    icon = "material-symbols:public",
    color = "#455A64",
)
data class RealmRoot(
    val sections: List<Ref<RealmSections.Root, RealmSection>> = emptyList(),
) : Resource

/**
 * A top level area of the realm, such as the library or the tags, owned by the root.
 *
 * The realm creates one instance of every concrete section type on start, so an extension adds a top level area by
 * declaring a concrete, non generic section type with the link field of its members. Section types must not declare
 * type parameters, because the realm could not choose their arguments.
 *
 * A section stands in the sidebar of the panel when it has a page, which is a presentation with the role `WORKSPACE`:
 *
 * ```kotlin
 * object QuestBoardPage : Authoring {
 *     val questBoardView =
 *         QuestBoardDefinition.presentation(roles = setOf(PresentationRole.WORKSPACE)) {
 *             quests { list() }
 *         }
 * }
 * ```
 *
 * Without one the section is internal: the sidebar leaves it out, while what it holds works like anything else.
 */
@TypewriterRecordContract
interface RealmSection : Resource

/** Ownership of the realm sections by the realm root. Deleting the root deletes every section. */
@ReferenceContract(REALM_SECTIONS_RELATION_ID)
interface RealmSectionsContract : Owning {
    @DeletionPolicy(RelationDeletePolicy.CASCADE)
    interface Root : One<RealmRoot>

    interface Section : Many<RealmSection>
}

const val REALM_SECTIONS_RELATION_ID = "da73861f6cae48bd8df1c834be4bff65"

/** The shell sidebar: every section of the realm that has a workspace, which it opens. Sections are never unlinked. */
object RealmNavigator : Authoring {
    val realmRootView =
        RealmRootDefinition.presentation(roles = setOf(PresentationRole.NAVIGATOR)) {
            sections {
                readOnly(true)
                onlyWithWorkspace()
                list()
            }
        }
}

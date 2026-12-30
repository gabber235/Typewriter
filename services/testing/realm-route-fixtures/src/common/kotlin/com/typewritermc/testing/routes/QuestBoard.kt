package com.typewritermc.testing.routes

import com.typewritermc.authoring.RealmSection
import com.typewritermc.types.DeletionPolicy
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Owning
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.RelationDeletePolicy
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/** A board of quests by their state, as an extension would write it: no books, no tags, and one state for a quest. */
@TypewriterType(id = "a0000000000000000000000000000a01")
@TypewriterDisplay(name = "Quest board")
data class QuestBoard(
    val quests: List<Ref<BoardQuests.Board, Quest>> = emptyList(),
    val states: List<Ref<BoardStates.Board, QuestState>> = emptyList(),
) : RealmSection

@TypewriterType(id = "a0000000000000000000000000000a02")
@TypewriterDisplay(name = "Quest")
data class Quest(
    val board: Ref<BoardQuests.Quest, QuestBoard>,
    val name: String = "",
    val state: Ref<QuestStates.Quest, QuestState>? = null,
) : Resource

@TypewriterType(id = "a0000000000000000000000000000a03")
@TypewriterDisplay(name = "Quest state")
data class QuestState(
    val board: Ref<BoardStates.State, QuestBoard>,
    val name: String = "",
) : Resource

@ReferenceContract("a0000000000000000000000000000a04")
interface BoardQuestsContract : Owning {
    @DeletionPolicy(RelationDeletePolicy.CASCADE)
    interface Board : One<QuestBoard>

    interface Quest : Many<com.typewritermc.testing.routes.Quest>
}

@ReferenceContract("a0000000000000000000000000000a05")
interface BoardStatesContract : Owning {
    @DeletionPolicy(RelationDeletePolicy.CASCADE)
    interface Board : One<QuestBoard>

    interface State : Many<QuestState>
}

@ReferenceContract(QUEST_STATES_RELATION_ID)
interface QuestStatesContract {
    interface Quest : Many<com.typewritermc.testing.routes.Quest>

    interface State : One<QuestState>
}

const val QUEST_STATES_RELATION_ID = "a0000000000000000000000000000a06"

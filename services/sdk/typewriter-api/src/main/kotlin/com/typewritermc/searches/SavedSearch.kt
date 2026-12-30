package com.typewritermc.searches

import com.typewritermc.authoring.AuthoringOnly
import com.typewritermc.authoring.RealmSection
import com.typewritermc.types.Acyclic
import com.typewritermc.types.Color
import com.typewritermc.types.DeletionPolicy
import com.typewritermc.types.Icon
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Owning
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.RelationDeletePolicy
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/** The searches section of the realm: it owns every [SavedSearch]. The realm creates its single instance. */
@TypewriterType(id = "5f1c7a0e9d3b4c62a8f04be17d92c6a5")
@TypewriterDisplay(
    name = "Searches",
    description = "Every saved search of the realm",
    icon = "material-symbols:manage-search",
    color = "#607D8B",
)
data class SavedSearches(
    val searches: List<Ref<SearchesSaved.Section, SavedSearch>> = emptyList(),
) : RealmSection,
    AuthoringOnly

/**
 * A [filter] with a name, for resources of any kind. Whoever uses it names the search and never copies its filter, so a
 * changed search changes everywhere.
 */
@TypewriterType(id = "c24e8b6fd1a7493e95b30c7fa6e81d49")
@TypewriterDisplay(
    name = "Saved search",
    description = "Finds whatever matches its filter, now and later",
    icon = "material-symbols:manage-search",
    color = "#607D8B",
)
data class SavedSearch(
    val section: Ref<SearchesSaved.Search, SavedSearches>,
    val name: String = "",
    val icon: Icon = Icon.Iconify("material-symbols:manage-search"),
    val color: Color = Color(0xff607d8bu),
    val filter: Filter = Filter.All(),
    /** The search this one looks inside of: it finds only what that search finds too. */
    val narrows: Ref<SearchNesting.Inner, SavedSearch>? = null,
) : AuthoringOnly

/**
 * Which resources match, as a creator stores it. It holds real links, so a tag it names knows about the search. A part
 * whose link is gone matches nothing.
 */
@TypewriterType(id = "0b9d5e27c8f144a3b6e2719ad04cf358")
sealed interface Filter {
    /** Resources of [type] and its subtypes. The type is stored as the `canonicalText` of its definition ID. */
    data class OfType(
        val type: String = "",
    ) : Filter

    /** [place] and everything in it. */
    data class Within(
        val place: Ref<FilterPlaces.Search, Resource>,
    ) : Filter

    /**
     * What links to [target] from one of [ends]. What links to the target from one of the ends in [through] counts as
     * the target too, at any depth.
     */
    data class Linked(
        val target: Ref<FilterTargets.Search, Resource>,
        val ends: List<String> = emptyList(),
        val through: List<String> = emptyList(),
    ) : Filter

    /** What another search finds. */
    data class Saved(
        val search: Ref<FilterSearches.User, SavedSearch>,
    ) : Filter

    /** What matches every one of [parts]. Without parts that is everything. */
    data class All(
        val parts: List<Filter> = emptyList(),
    ) : Filter

    /** What matches one of [parts]. Without parts that is nothing. */
    data class AnyOf(
        val parts: List<Filter> = emptyList(),
    ) : Filter

    data class Not(
        val part: Filter,
    ) : Filter
}

@ReferenceContract(SEARCHES_SAVED_RELATION_ID)
interface SearchesSavedContract : Owning {
    @DeletionPolicy(RelationDeletePolicy.CASCADE)
    interface Section : One<SavedSearches>

    interface Search : Many<SavedSearch>
}

@ReferenceContract(SEARCH_NESTING_RELATION_ID)
interface SearchNestingContract : Acyclic {
    interface Inner : Many<SavedSearch>

    interface Outer : One<SavedSearch>
}

@ReferenceContract(FILTER_SEARCHES_RELATION_ID)
interface FilterSearchesContract : Acyclic {
    interface User : Many<SavedSearch>

    interface Used : Many<SavedSearch>
}

@ReferenceContract(FILTER_PLACES_RELATION_ID)
interface FilterPlacesContract {
    interface Search : Many<SavedSearch>

    interface Place : Many<Resource>
}

@ReferenceContract(FILTER_TARGETS_RELATION_ID)
interface FilterTargetsContract {
    interface Search : Many<SavedSearch>

    interface Target : Many<Resource>
}

const val SEARCHES_SAVED_RELATION_ID = "7ac3f10b52de4e8d9164b8e05f7d2c3a"
const val SEARCH_NESTING_RELATION_ID = "e8d64b1f0c9a47b5832f6ad17be50c94"
const val FILTER_SEARCHES_RELATION_ID = "3190ce7ab46f4d2fa5d8e61c07fb9b82"
const val FILTER_PLACES_RELATION_ID = "96f2ab3d7e054c18b0c7d45fe8a16e73"
const val FILTER_TARGETS_RELATION_ID = "d57b08e4a1cf4396975ea20c6f3d81bb"

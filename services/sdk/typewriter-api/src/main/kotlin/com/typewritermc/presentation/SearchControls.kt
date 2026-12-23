package com.typewritermc.presentation

import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.presentation.PopupSide
import skirout.editor.v1.presentation.SearchSelectionMode
import skirout.editor.v1.presentation.SearchSelectorMultiplicity
import skirout.editor.v1.presentation.SearchSelectorValues
import skirout.editor.v1.type_catalog.CapabilityId
import skirout.editor.v1.type_catalog.ExpressionBindingId
import skirout.editor.v1.type_catalog.TypeTemplate
import kotlin.time.Duration

interface SearchInputScope<Value, Row, Key> :
    TextEntryAppearanceScope,
    InputContentScope,
    PopupAppearanceScope {
    val query: Expr<String, Handled>
    val sources: SearchSources

    fun selectors(configure: SearchSelectorsScope.() -> Unit)

    fun result(configure: SearchResultScope<Value, Row, Key>.() -> Unit)

    fun summary(body: Layout.() -> Unit)

    fun initialQuery(value: String)

    fun initialQuery(value: Expr<String, Handled>)

    fun customValue(value: Expr<Value, Handled>)

    fun selectionMode(value: SearchSelectionMode)

    fun provider(source: SearchProviderSpec<Row, Key>)

    fun popupSide(value: PopupSide)

    fun emptyText(value: String)

    fun emptyText(value: Expr<String, Handled>)

    fun loadingText(value: String)

    fun loadingText(value: Expr<String, Handled>)

    fun empty(body: Layout.() -> Unit)

    fun loading(body: Layout.() -> Unit)
}

/**
 * Describes portable search sources for the consuming editor runtime to execute.
 * A source states the key that identifies each of its rows, and merged sources must identify rows the same way.
 * Sources share the search input's result mapping and selectors. Decorations wrap in call order, so the last
 * decoration becomes the outermost provider. Network work, query cancellation, caches, and history are owned by the consumer.
 */
interface SearchSources {
    fun <Row, Key> staticValues(
        values: Expr<List<Row>, Handled>,
        key: (Expr<Row, Handled>) -> Expr<Key, Handled>,
    ): SearchProviderSpec<Row, Key>

    /**
     * Searches the rows of [source]. [where] only leaves rows out, and never changes how the others are matched or
     * ordered.
     *
     * The realm searches a projected source, made with [projectedCollectionSource], the way global search does. A row
     * matches when every word of the query is part of its name or content, in any case. Rows named exactly like the
     * query come first, then names that start with it, then names with every word, then matches in the content. Equal
     * rows follow their name, then their key.
     *
     * Such a search refuses [rank][SearchProviderSpec.rank] and [cache], also around a [merge] that contains it. The
     * searches merged beside it may still use both. Rows supplied through [collectionSource] have no such limit.
     */
    fun <Row, Key> collection(
        source: CollectionSource<Row, Key>,
        where: PortableRowPredicate<Row>? = null,
    ): SearchProviderSpec<Row, Key>

    fun <Row, Key> httpJson(
        key: (Expr<Row, Handled>) -> Expr<Key, Handled>,
        configure: HttpJsonSearchScope<Row>.() -> Unit,
    ): SearchProviderSpec<Row, Key>

    fun <Payload, Row, Key> realmCallback(
        capability: SearchCapability<Payload, Row>,
        payload: Expr<Payload, Handled>,
        key: (Expr<Row, Handled>) -> Expr<Key, Handled>,
    ): SearchProviderSpec<Row, Key>

    fun <Row, Key> merge(vararg sources: SearchProviderSpec<Row, Key>): SearchProviderSpec<Row, Key>

    companion object : SearchSources by DefaultSearchSources
}

interface SearchProviderSpec<Row, Key> {
    /**
     * Wraps this search in [decoration].
     *
     * @throws IllegalArgumentException when [decoration] ranks or caches a search that reads a projected collection,
     * directly or through a merge. See [SearchSources.collection].
     */
    fun decorate(decoration: SearchDecoration): SearchProviderSpec<Row, Key>

    /**
     * Orders the results by the declared fields.
     *
     * @throws IllegalArgumentException when no field is declared, a weight is not positive, or this search reads a
     * projected collection, which the realm already ranks. See [SearchSources.collection].
     */
    fun rank(configure: RankingScope<Row>.() -> Unit): SearchProviderSpec<Row, Key>
}

/** Wraps a search provider. Expressions are lowered with the search input's query and selectors bound. */
sealed interface SearchDecoration {
    data class Gate(
        val condition: Expr<Boolean, Handled>,
        val guidance: Expr<String, Handled>?,
    ) : SearchDecoration

    data class Debounce(
        val duration: Duration,
    ) : SearchDecoration

    data class Cache(
        val capacity: Int,
        val retainStaleResults: Boolean,
    ) : SearchDecoration

    data class Limit(
        val maximum: Expr<Int, Handled>,
    ) : SearchDecoration

    data object Distinct : SearchDecoration

    data class History(
        val key: String,
        val label: Expr<String, Handled>,
        val capacity: Int,
    ) : SearchDecoration

    data class Section(
        val id: String,
        val label: Expr<String, Handled>,
    ) : SearchDecoration

    data class Rank(
        val fields: List<SearchRankingField>,
    ) : SearchDecoration
}

/** A ranking key evaluated with the result row bound, of any comparable type, and its weight. */
data class SearchRankingField(
    val expression: Expr<*, Handled>,
    val weight: Int,
)

fun <Row, Key> SearchProviderSpec<Row, Key>.gate(
    condition: Expr<Boolean, Handled>,
    guidance: Expr<String, Handled>? = null,
): SearchProviderSpec<Row, Key> = decorate(SearchDecoration.Gate(condition, guidance))

fun <Row, Key> SearchProviderSpec<Row, Key>.debounce(duration: Duration): SearchProviderSpec<Row, Key> =
    decorate(SearchDecoration.Debounce(duration))

/**
 * Keeps the results of up to [capacity] earlier queries.
 *
 * @throws IllegalArgumentException when this search reads a projected collection, directly or through a merge, since
 * kept rows would miss later edits. See [SearchSources.collection].
 */
fun <Row, Key> SearchProviderSpec<Row, Key>.cache(
    capacity: Int,
    retainStaleResults: Boolean,
): SearchProviderSpec<Row, Key> = decorate(SearchDecoration.Cache(capacity, retainStaleResults))

fun <Row, Key> SearchProviderSpec<Row, Key>.limit(maximum: Expr<Int, Handled>): SearchProviderSpec<Row, Key> =
    decorate(SearchDecoration.Limit(maximum))

fun <Row, Key> SearchProviderSpec<Row, Key>.distinct(): SearchProviderSpec<Row, Key> = decorate(SearchDecoration.Distinct)

fun <Row, Key> SearchProviderSpec<Row, Key>.history(
    key: String,
    label: Expr<String, Handled>,
    capacity: Int,
): SearchProviderSpec<Row, Key> = decorate(SearchDecoration.History(key, label, capacity))

fun <Row, Key> SearchProviderSpec<Row, Key>.section(
    id: String,
    label: Expr<String, Handled>,
): SearchProviderSpec<Row, Key> = decorate(SearchDecoration.Section(id, label))

interface SearchSelectorsScope {
    fun selector(
        id: String,
        key: String,
        values: SearchSelectorValues = SearchSelectorValues.FREE_TEXT,
        caseSensitive: Boolean = false,
        multiplicity: SearchSelectorMultiplicity = SearchSelectorMultiplicity.SINGLE,
        color: Long? = null,
    ): Expr<Any?, Handled>
}

/**
 * Maps a row to the value a choice writes and to its displayed presentation. The source of the row states its
 * [key]; the selected value can differ from both the row and that key. Required mappings are checked when the
 * search input is captured; a row's [presentation] body is captured with it.
 */
interface SearchResultScope<Value, Row, Key> {
    val row: Expr<Row, Handled>

    val key: Expr<Key, Handled>

    fun selectedValue(value: Expr<Value, out com.typewritermc.expression.MissingPolicy>)

    fun presentation(body: Layout.() -> Unit)

    fun label(value: Expr<String, Handled>)
}

interface PortableRowPredicate<Row> {
    val expression: Expr<Boolean, Handled>
}

fun <Row> rowPredicate(expression: Expr<Boolean, Handled>): PortableRowPredicate<Row> =
    object : PortableRowPredicate<Row> {
        override val expression = expression
    }

interface HttpJsonSearchScope<Row> {
    val query: Expr<String, Handled>

    fun uri(value: Expr<String, Handled>)

    fun parameter(
        name: String,
        value: Expr<String, Handled>,
        omitIfEmpty: Boolean = false,
    )

    fun result(
        path: String,
        type: TypeTemplate,
    )

    fun context(
        id: String,
        path: String,
        type: TypeTemplate,
    ): Expr<Any?, Handled>

    fun timeout(value: Duration)
}

/** A Realm search capability with its payload and row types, so the payload and the result mapping are checked. */
interface SearchCapability<Payload, Row> {
    val id: CapabilityId

    val payload: TypeTemplate

    val row: TypeTemplate
}

interface RankingScope<Row> {
    val row: Expr<Row, Handled>

    fun field(
        value: Expr<*, Handled>,
        weight: Int = 1,
    )
}

internal sealed interface SearchProviderDescription<Row> {
    data class Static<Row>(
        val values: Expr<List<Row>, Handled>,
        val key: Expr<*, Handled>,
    ) : SearchProviderDescription<Row>

    data class Collection<Row>(
        val source: CollectionSource<Row, *>,
        val predicate: Expr<Boolean, Handled>?,
    ) : SearchProviderDescription<Row>

    data class HttpJson<Row>(
        val uri: Expr<String, Handled>,
        val parameters: List<HttpParameter>,
        val resultPath: String,
        val resultType: TypeTemplate,
        val contexts: List<HttpContext>,
        val timeout: Duration,
        val key: Expr<*, Handled>,
    ) : SearchProviderDescription<Row>

    data class RealmCallback<Row>(
        val capability: SearchCapability<*, Row>,
        val payload: Expr<*, Handled>,
        val key: Expr<*, Handled>,
    ) : SearchProviderDescription<Row>

    data class Merge<Row>(
        val children: List<DefaultSearchProviderSpec<Row, *>>,
    ) : SearchProviderDescription<Row>
}

internal data class HttpParameter(
    val name: String,
    val value: Expr<String, Handled>,
    val omitIfEmpty: Boolean,
)

internal data class HttpContext(
    val binding: ExpressionBindingId,
    val path: String,
    val type: TypeTemplate,
)

internal data class DefaultSearchProviderSpec<Row, Key>(
    val description: SearchProviderDescription<Row>,
    val decorations: List<SearchDecoration> = emptyList(),
) : SearchProviderSpec<Row, Key> {
    override fun decorate(decoration: SearchDecoration): SearchProviderSpec<Row, Key> {
        description.projectedSourceId()?.let { decoration.requireAllowedOnProjected(it) }
        return copy(decorations = decorations + decoration)
    }

    override fun rank(configure: RankingScope<Row>.() -> Unit): SearchProviderSpec<Row, Key> {
        val fields = mutableListOf<SearchRankingField>()
        val row = resultRow<Row>()
        val scope =
            object : RankingScope<Row> {
                override val row = row

                override fun field(
                    value: Expr<*, Handled>,
                    weight: Int,
                ) {
                    require(weight > 0) { "Search ranking weight must be positive." }
                    fields += SearchRankingField(value, weight)
                }
            }
        scope.configure()
        require(fields.isNotEmpty()) { "Search ranking must declare at least one field." }
        return decorate(SearchDecoration.Rank(fields))
    }
}

/** The first projected collection this search reads, directly or through its merged searches. */
private fun SearchProviderDescription<*>.projectedSourceId(): String? =
    when (this) {
        is SearchProviderDescription.Collection<*> -> source.id.takeIf { source.rows is CollectionRows.Projected }

        is SearchProviderDescription.Merge<*> -> children.firstNotNullOfOrNull { it.description.projectedSourceId() }

        is SearchProviderDescription.Static<*>,
        is SearchProviderDescription.HttpJson<*>,
        is SearchProviderDescription.RealmCallback<*>,
        -> null
    }

private fun SearchDecoration.requireAllowedOnProjected(sourceId: String) {
    require(this !is SearchDecoration.Rank) {
        "A search over the projected collection $sourceId cannot use rank, because the realm already ranks all of its rows. " +
            "Remove rank, or rank only the other searches before merging them."
    }
    require(this !is SearchDecoration.Cache) {
        "A search over the projected collection $sourceId cannot use cache, because cached rows would miss later edits. " +
            "Remove cache, or cache only the other searches before merging them."
    }
}

internal object DefaultSearchSources : SearchSources {
    override fun <Row, Key> staticValues(
        values: Expr<List<Row>, Handled>,
        key: (Expr<Row, Handled>) -> Expr<Key, Handled>,
    ): SearchProviderSpec<Row, Key> = DefaultSearchProviderSpec(SearchProviderDescription.Static(values, key(resultRow())))

    override fun <Row, Key> collection(
        source: CollectionSource<Row, Key>,
        where: PortableRowPredicate<Row>?,
    ): SearchProviderSpec<Row, Key> =
        DefaultSearchProviderSpec(
            SearchProviderDescription.Collection(source, where?.expression),
        )

    override fun <Row, Key> httpJson(
        key: (Expr<Row, Handled>) -> Expr<Key, Handled>,
        configure: HttpJsonSearchScope<Row>.() -> Unit,
    ): SearchProviderSpec<Row, Key> {
        val scope = DefaultHttpJsonSearchScope<Row>()
        scope.configure()
        return DefaultSearchProviderSpec(scope.description(key(resultRow())))
    }

    override fun <Payload, Row, Key> realmCallback(
        capability: SearchCapability<Payload, Row>,
        payload: Expr<Payload, Handled>,
        key: (Expr<Row, Handled>) -> Expr<Key, Handled>,
    ): SearchProviderSpec<Row, Key> =
        DefaultSearchProviderSpec(SearchProviderDescription.RealmCallback(capability, payload, key(resultRow())))

    override fun <Row, Key> merge(vararg sources: SearchProviderSpec<Row, Key>): SearchProviderSpec<Row, Key> {
        val children = sources.map { it.runtime() }
        require(children.isNotEmpty()) { "Merged search providers must contain at least one child." }
        return DefaultSearchProviderSpec(SearchProviderDescription.Merge(children))
    }
}

private class DefaultHttpJsonSearchScope<Row> : HttpJsonSearchScope<Row> {
    override val query = com.typewritermc.expression.inputExpression<String, Handled>(SEARCH_QUERY)
    private var uri: Expr<String, Handled>? = null
    private val parameters = mutableListOf<HttpParameter>()
    private var resultPath: String? = null
    private var resultType: TypeTemplate? = null
    private val contexts = mutableListOf<HttpContext>()
    private var timeout = Duration.parse("10s")

    override fun uri(value: Expr<String, Handled>) {
        uri = value
    }

    override fun parameter(
        name: String,
        value: Expr<String, Handled>,
        omitIfEmpty: Boolean,
    ) {
        require(name.isNotBlank()) { "HTTP search parameter name must not be blank." }
        parameters += HttpParameter(name, value, omitIfEmpty)
    }

    override fun result(
        path: String,
        type: TypeTemplate,
    ) {
        resultPath = path
        resultType = type
    }

    override fun context(
        id: String,
        path: String,
        type: TypeTemplate,
    ): Expr<Any?, Handled> {
        require(id.isNotBlank()) { "HTTP search context id must not be blank." }
        val binding = ExpressionBindingId(value = "search_context.$id")
        contexts += HttpContext(binding, path, type)
        return com.typewritermc.expression.inputExpression(binding)
    }

    override fun timeout(value: Duration) {
        require(value.isPositive()) { "HTTP search timeout must be positive." }
        timeout = value
    }

    fun description(key: Expr<*, Handled>): SearchProviderDescription.HttpJson<Row> =
        SearchProviderDescription.HttpJson(
            requireNotNull(uri) { "HTTP search must declare a URI." },
            parameters.toList(),
            requireNotNull(resultPath) { "HTTP search must declare a result path." },
            requireNotNull(resultType) { "HTTP search must declare a result type." },
            contexts.toList(),
            timeout,
            key,
        )
}

internal fun <Row, Key> SearchProviderSpec<Row, Key>.runtime(): DefaultSearchProviderSpec<Row, Key> =
    this as? DefaultSearchProviderSpec<Row, Key>
        ?: throw IllegalArgumentException("Search providers must be created by SearchSources.")

internal val SEARCH_QUERY = ExpressionBindingId(value = "search_query")
internal val SEARCH_RESULT_ROW = ExpressionBindingId(value = "search_result")
internal val SEARCH_RESULT_KEY = ExpressionBindingId(value = "search_result_key")

internal fun <Row> resultRow(): Expr<Row, Handled> = com.typewritermc.expression.inputExpression(SEARCH_RESULT_ROW)

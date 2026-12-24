package com.typewritermc.presentation

import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.MayBeMissing
import com.typewritermc.expression.inputExpression
import com.typewritermc.live.Live
import com.typewritermc.types.template
import com.typewritermc.types.use
import skirout.editor.v1.presentation.LiveCardinality
import skirout.editor.v1.presentation.LiveKeyExpression
import skirout.editor.v1.presentation.PickHandler
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.presentation.PresentationNode
import skirout.editor.v1.type_catalog.TypeDefinitionId

internal class RuntimePresentationLive(
    private val state: PresentationBuildState,
    private val target: MutableList<PresentationNode>,
) : PresentationLive {
    override fun <T : Live, Scope : Any> watch(
        key: LiveValueKey<T, Scope>,
        states: LiveStates<Scope>.() -> Unit,
    ) = live(key.type, key.keys, LiveCardinality.ONE) { value ->
        RuntimeLiveStates(state, key.expressions.create(value)).apply(states)
    }

    override fun <T : Live, Scope : Any> watch(
        keys: LiveValuesKey<T, Scope>,
        states: LiveListStates<T, Scope>.() -> Unit,
    ) = live(keys.type, keys.keys, LiveCardinality.ALL) { value ->
        val values: Expr<List<T>, Handled> = value.typed()
        val shown = RuntimeLiveStates(state, values)
        object : LiveListStates<T, Scope>, LiveStates<Expr<List<T>, Handled>> by shown {
            override fun each(body: Layout.(Scope) -> Unit) {
                present { all -> repeated<T, T>(all) { body(keys.expressions.create(item)) } }
            }
        }.states()
        shown
    }

    private fun live(
        type: TypeDefinitionId,
        keys: Map<String, Expr<*, *>>,
        cardinality: LiveCardinality,
        show: (Expr<*, Handled>) -> RuntimeLiveStates<*>,
    ) {
        val record = type.template(emptyList())
        val fields = state.type.rebind(record)
        val lowered =
            keys.map { (name, value) ->
                LiveKeyExpression(name = name, value = state.lower(value, fields.field(name).type, mayBeMissing = true))
            }
        state.type(type.use())
        val shown = if (cardinality == LiveCardinality.ALL) listSlot(record) else record
        state.introduce("live.value", shown, mayBeMissing = false) { value ->
            state.introduce("live.reason", TEXT_SLOT, mayBeMissing = false) { reason ->
                val states = show(inputExpression<Any?, Handled>(value.id))
                target +=
                    state.node(
                        PresentationElement.createLive(
                            type = type,
                            keys = lowered,
                            cardinality = cardinality,
                            valueBinding = value,
                            present = requireNotNull(states.present) { "A watch must declare what is present." },
                            absent = requireNotNull(states.absent) { "A watch must declare what it shows when the value is absent." },
                            loading = states.loading,
                            reasonBinding = reason,
                            unavailable = states.unavailable?.let { body -> state.presentation { body(inputExpression(reason.id)) } },
                        ),
                    )
            }
        }
    }

    override fun picks(handlers: PicksScope.() -> Unit) {
        val declared = mutableListOf<PickHandler>()
        val scope =
            object : PicksScope {
                override fun <Scope : Any> on(
                    event: PickableEvent<Scope>,
                    reaction: PickReactions.(Scope) -> PickReaction,
                ) {
                    val id = event.definition.id
                    require(declared.none { it.event == id }) { "A picked event has one handler." }
                    state.type(id.use())
                    state.introduce("picked", id.template(emptyList()), mayBeMissing = false) { picked ->
                        val pick = event.eventExpressions.create(inputExpression<Any?, MayBeMissing>(picked.id))
                        declared +=
                            PickHandler(event = id, eventBinding = picked, reaction = PickReactions().reaction(pick).lower(state))
                    }
                }
            }
        scope.handlers()
        require(declared.isNotEmpty()) { "Picks need at least one handler." }
        target += state.node(PresentationElement.createPicks(handlers = declared))
    }
}

private class RuntimeLiveStates<Value>(
    private val state: PresentationBuildState,
    private val value: Value,
) : LiveStates<Value> {
    var present: PresentationNode? = null
        private set
    var absent: PresentationNode? = null
        private set
    var loading: PresentationNode? = null
        private set
    var unavailable: (Layout.(Expr<String, Handled>) -> Unit)? = null
        private set

    override fun present(body: Layout.(Value) -> Unit) {
        check(present == null) { "A watch declares its present content once." }
        present = state.presentation { body(value) }
    }

    override fun absent(body: Layout.() -> Unit) {
        check(absent == null) { "A watch declares its absent content once." }
        absent = state.presentation(body)
    }

    override fun loading(body: Layout.() -> Unit) {
        check(loading == null) { "A watch declares its loading content once." }
        loading = state.presentation(body)
    }

    override fun unavailable(body: Layout.(reason: Expr<String, Handled>) -> Unit) {
        check(unavailable == null) { "A watch declares its unavailable content once." }
        unavailable = body
    }
}

/** The binding is declared as a list of the watched type, which is what the caller names. */
@Suppress("UNCHECKED_CAST")
private fun <V> Expr<*, Handled>.typed(): Expr<V, Handled> = this as Expr<V, Handled>

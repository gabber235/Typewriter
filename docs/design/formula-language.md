# Formula language

How formulas work: the field kind that holds them, how content tells the type system what it means, which names a formula can see, how formulas are checked while a creator types, and how and where they run.

Formulas are their own language with their own interpreter in the shared `formula` module. They are not the v1 portable expressions. Portable expressions encode operations the panel must perform; they have no roots, no members on types, and no per field context. Formulas never reuse the expression AST (`ExpressionNode`) or `PortableExpressionChecker`.

The product intent and full syntax tour live in [../vision/formulas.md](../vision/formulas.md). The primitives this builds on are in [overview.md](overview.md).

## Three ideas

A formula is built from three ideas:

- **Types**: every value has a catalog type.
- **Functions**: members and operators are plain functions. Context parameters are filled from scope by name and type, or explicitly; normal parameters are always passed.
- **Scope**: typed named values. Lambdas and blocks stack more levels on top.

Sugar keeps formulas short: nothing in scope needs a prefix, and a call needs no parentheses when nothing is left to pass.

```
quest.coins >= 100 && (protagonist.party?.bank ?: 0) > 0
```

Formulas are side effect free. Conditions, text, verdicts and derives are pure. Update fields describe changes as values and the entry applies them (see [Changes fields](#changes-fields)).

## The Formula primitive in Kotlin

Kotlin formulas are provider functions ([Standard library](#standard-library)); there is no separate derived value concept. A handler reads a `Var` field of its entry in the body, through the generated accessor: `message()` on `Triggered<E>`, `entry.condition()` on a `Candidate<E>`. The context is filled from the scope. An entry value is never a parameter, and a parameter named like a field is a build error that names the accessor ([events-and-handlers.md](events-and-handlers.md#reading-entry-values)).

A derive reads a field in its body in the same way: `spoken.minLines()`. That read is tracked too. When it finds no value, the derive gives nothing this run and reruns when the value arrives, as a [watched formula](live-data.md#formula-changes) does. The same call in a chain handler is one inline read and is not tracked ([live-data.md](live-data.md#formula-changes)).

```kotlin
@Rule
fun Running<SpokenDialogueEntry>.view(who: Protagonist) = SpokenView(step, who, minLines())   // a field of the entry, read in the body
```

Formulas stop propagating when their value is unchanged, and derives run only after all formulas have settled. Derives and their result kinds are in [stored-data.md](stored-data.md), [live-data.md](live-data.md) and [interactions.md](interactions.md).

## Var<T, C>: the one field kind

Every formula field on an entry or resource is `Var<T, C>`. `T` is the value type; `C` is the formula context (what the field's formulas can see). The field text is only the expression, never `amount = ...`.

```kotlin
@TypewriterType(...)
data class GiveCoinsActionEntry(
    /* page, name, placement */
    override val inputs: List<EntryInput> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    val amount: Var<Int, PlayerContext>,
    val message: Var<RichText, PlayerContext>,
    override val triggers: List<Link> = emptyList(),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry
```

What `T` is decides what the text may be:

| `T` | The text is | Example text |
| --- | --- | --- |
| A plain type (`Int`, `RichText`, a record) | An expression of that type | `quest.reward * 2` |
| A function type | The function body; the parameters are in scope. A constant ignores them | `protagonist.level * 10` or `12` |
| `Changes` | Change lines | `quest.coins += 50` |
| `Type` | A type expression | `Map<Ref<Npc>, Mood>?` |

Each field has a plain mode (the normal editor for `T`) and a formula mode (text). The panel toggles between them.

### Stored form

A formula is a function value: a formula for `Var<Int, PlayerContext>` has type `context(engine: Engine, protagonist: Protagonist) () -> Int`. A formula context `C` is the context parameters of that function type. `Var`, `Formula`, `FormulaReference` and `TextSpan` are ordinary declared types in `typewriter-api` (`formula/FormulaModel.kt`):

```kotlin
@TypewriterType(id = FORMULA_TYPE_ID)
data class Formula(
    val source: String,
    val references: List<FormulaReference>,
)

@TypewriterType(id = FORMULA_REFERENCE_TYPE_ID)
data class FormulaReference(
    val at: TextSpan,                                  // UTF-16 units, end exclusive
    val target: Ref<ContentReferences.Source, Resource>,
    val output: String? = null,                        // the name means what the target entry gives under this name
    val key: String? = null,                           // built, not merged: the variable named here takes this key from that output
)

@TypewriterType(id = VAR_TYPE_ID)
sealed interface Var<T, C> {
    data class Value<T, C>(val value: T) : Var<T, C>
    data class Computed<T, C>(val formula: Formula) : Var<T, C>
}
```

- Every function type is stored as a `Formula` record: the checked catalog resolves `TypeUse.function` to `Formula`'s schema, while the function type stays the type used for checking. Names in `source` resolve against where the value sits, so no captured values are stored.
- `Var<T, C>` is a closed record with the cases `Value` and `Computed` (`member` ids under `Var`), so the plain and formula toggle is picking a case (`concreteForms`), the stored form is `NamedValue.actual_type`, and Kotlin decodes it like any sealed type. A plain value nests one level: `Var.Value { value: 50 }`. `C` is only a marker in Kotlin: an interface whose properties are what the formula may read.
- KSP lowers the Kotlin context slot: `Var<Int, PlayerContext>` becomes `Var<Int, context(engine: Engine, protagonist: Protagonist) () -> Int>`, and `Var<Int>` becomes `Var<Int, () -> Int>`. This is one converter rule, next to the one for `Ref`.
- Pure only contexts (`PublishScope`, `TypeScope`) provide no context parameters and lower to `() -> T`. Only context parameters reach stored or live data, so a function type without context is pure by construction (see [Where formulas run](#where-formulas-run)).
- A function typed `T` needs no special case in storage: `Var.Value.value` is already a `Formula`, so its editor is the body editor with no formula switch. A `Var.Computed` at such a field is one finding (`formula_computed_function`) and is not evaluated, because its text would see no parameters.
- A formula reads a `Var` as its value wherever it sits: a field, a list item, a map value or a nested record, worked out when read. `List<Var<Int>>` reads as `List<Int>`.

The editor follows from `T`:

| `T` | Editor | Stored as |
| --- | --- | --- |
| A plain type (`Int`, `Boolean`, a record) | Plain input with a switch to formula mode | `Value(50)` or `Computed("base_reward * 2")` |
| A type with a `template` provider (`String`) | Template editor with a switch to formula mode | Without holes `Value("Hello")`; with holes `Computed` whose `source` is the string template expression it means (`"Total: ${total}"`) |
| A function type | Body editor under the read only signature, no switch | `Value(Formula("level * 2"))` |

The template editor ([Text templates](#text-templates)) shows the body without quotes. The body is the inside of the string literal except that `"` is typed freely and saved as `\"`; `${...}` is a hole, `\$` a literal `$`, `\\` a backslash, and string literals accept real line breaks. One panel function, covered by unit tests, maps positions: source position = body position + 1 + the number of `"` before it.

```
body:    She said "hi" to ${npc}
source:  "She said \"hi\" to ${npc}"
```

The panel selects these editors through presentations, with no special case in editor selection:

- `Var` has a default presentation declared next to it in the contracts, built from existing elements: a header toggle (`HeaderBooleanToggleItem`) that switches the concrete form, and a `polymorphic_match` that shows `default_presentation` of `T` for `Value` and `formula_input` for `Computed`. Plain mode is therefore `T`'s own editor.
- `formula_input` is the one new presentation element: a code editor bound to a `Formula` with the modes expression, template and body. It opens the `WatchFormula` subscription and renders the display text, diagnostics, completions, hover and value.
- `formula_input` is built on Flutter's own text field, with no editor package: a `TextEditingController` whose `buildTextSpan` colors references and underlines `TextSpan` details from the snapshot, and a completion popup anchored at the caret with keyboard handling through `Shortcuts` and `Actions`. Typing, mobile keyboards, IME, selection and accessibility come from the platform text field; formulas need no line numbers or folding. Packages checked 2026-11-02: `re_editor` leaves completion UI to the caller, `flutter_code_editor` has no web support, `code_forge` needs a separate web package.
- The panel knows the mode before contacting the realm: function types are visible as `TypeUse.function`, and KSP marks types that have a `template` provider in the editor catalog.

A formula stores no editor mode: on load the template editor opens for a `Value` and for a `Computed` whose `source` is exactly one string template literal; any other formula opens in formula mode.

### Function typed fields

Function types are a structural catalog type with no id:

```
struct FunctionParameterTemplate { name: string = 0; type: TypeTemplate = 1; }
struct FunctionTypeTemplate {
  context: [FunctionParameterTemplate|name] = 0;
  parameters: [FunctionParameterTemplate|name] = 1;
  result: TypeTemplate = 2;
}
// TypeTemplate.function = 5; TypeUse.function = 4 holds the same shape over TypeUse
```

- **Context** parameters fill from scope by name and type, innermost scope level first (decided 2026-12-27), for variables, Definitions and functions of an extension alike. With only a `victim` in scope, `is_veteran` and `coins` are both an error, and `victim.is_veteran` works. The same rule holds for live values, such as `health`. In V1 functions still fill by type alone. Filling by name and type is built and not merged, see [the build graph](build-graph.md). They can also be passed by name. A dot call fills the first one: `player.health` is `health(player)`.
- **Normal** parameters are passed explicitly, by position or name, so `bonus` with `level: Int` never picks up an unrelated `Int` from scope.
- Both are in scope in the body by name. A body has no member scope, so a field needs its dot: `club.bank`, not `bank`. A variable fills its keys as everywhere, so with a `protagonist` in the context `quests_done` is short for `protagonist.quests_done`.
- Function types carry no default arguments; defaults stay on declared functions.
- Written as `context(protagonist: Protagonist) (level: Int) -> Int`; without context it is `(level: Int) -> Int`.

Kotlin maps onto this: an extension receiver is the first context parameter, and normal parameters stay normal. A receiver that is an identity is called after its type, so `fun Protagonist.initials()` has the context parameter `protagonist`; any other receiver is called `this`, and only a dot or an argument fills it. The key of a mirror without a name of its own is called after its type too. This naming is built and not merged; in V1 every receiver is called `this`. Generated Kotlin goes the other way: the first context parameter becomes the receiver. Handler parameters and stored reader keys are context parameters. A provider function can take only `FormulaCall` in `context(...)` today, so `context(engine: Engine) fun papi(name: String)` is refused until that is extended.

A book variable of function type lets each instance supply a constant or a formula:

```
reward: context(protagonist: Protagonist) () -> Int
// instance A: 12
// instance B: protagonist.level * 10
```

The book then reads `book.reward`. Dot calls fill the first context parameter: `club.members` is `members(club)`. Right behind a variable, `saved`, `current` and `overridden` are [taken](overrides.md#reading).

### One way to call

`f(a, b, c)` is always the same as `a.f(b, c)` (decided 2026-12-27). It holds for variables, Definitions, and functions of an extension alike, and the dot fills the first parameter, whether that is a context parameter or an ordinary one:

```
coins(alice)             alice.coins
rank(guild, alice)       guild.rank(alice)
members(club)            club.members
drop(club)               club.drop()
```

- The keys of a variable are context parameters, in their order. One that is left out is filled from scope by name and type, as for every function: `guild.rank` uses `protagonist`. Without one in scope it is an error.
- A call that [makes a new thing](stored-data.md#making-one) never fills a key from scope.
- A field of a thing always needs its dot: `club.bank`, never only `bank`. When a name after a dot could be several things, a field, what an entry gives and what an engine value offers win over a variable. A function that already takes such a value keeps its meaning in an existing formula, and the variable takes the name once a creator edits that formula. When a value fits two keys of a variable, as in `alice.friendship` with the keys `from` and `to`, the dot does not say which one, so it is an error. Then write both keys in a call.

In V1 the dot works for context parameters. Built and not merged: a variable after a dot, to read and to write, such as `victim.coins += 5`. Designed, not built: a variable called with its keys, such as `coins(alice)`, and a dot that fills the first ordinary parameter. See [the build graph](build-graph.md).

### Type fields

A field holding a type is `Var<Type, TypeScope>`. Plain mode is a type picker: scalars, generics with argument slots, nullable, function types with named parameter rows and a result, and inline records with named field rows. The same picker chooses a resource's type argument (a `Definition`'s `T`). It is the existing panel type picker (`authored_type_picker.dart`) extended, not a second one: its search list holds code types from the local editor catalog plus creator types in scope from the realm (type position completions of the `WatchFormula` subscription, the existing `scopeAt`); structured builders add function types (context rows, parameter rows, result) and inline records and unions; and an "as text" input is `formula_input` in a fourth mode, `type`. Rows and text both store the same `TypeUse` and declarations. Text mode writes the type as text, parsed by the formula parser's type grammar and checked live:

```
(protagonist: Protagonist, town: Town) -> Int
Map<Ref<Npc>, Mood>?
```

A `Type` value is the catalog's own `TypeUse`, stored as `DataValue.type_use` (scalar kind `type`). Kotlin holds it as a value class in `typewriter-contracts` (`types/Type.kt`):

```kotlin
@JvmInline
value class Type(val use: TypeUse)
```

Records, unions and enums a type value declares are full `TypeDefinition`s on the resource that holds the value, `AuthoringRecord.types`, so a declaration can sit in any type position: a list item, a nullable, a function result, or nested inside another declaration.

```
enum TypeId { declared = 1; qualified = 2; member: MemberTypeId = 3; content: ContentTypeId = 4; }
struct MemberTypeId { owner: TypeId = 0; name: string = 1; }
struct ContentTypeId { resource: ResourceId = 0; key: ContentKey = 1; }
enum ContentKey { generated: string = 1; field: string = 2; derived: string = 3; }
```

- A declaration's id is `content(resource, generated(key))`: the resource that declares it and a generated key, which survives a reorder, a rename and a retype. A use may instead name `content(resource, field(name))`, which means whatever that field holds: a declaration by its generated key, or a plain type such as an alias. So a stored use of a creator type is live, an alias works in a stored position, and a retype keeps its users. Field keys expand at the catalog boundary through one walk that resolve and `definition` share; the compiler expands them in published content.
- Each case is its own declaration with id `member(owner, name)` under its union. A case is always a new declaration (a record, possibly empty, or a nested union), and a content type's only parent is its own union. The type of a [variable with fields](stored-data.md#one-value-or-the-thing) is not declared here: the variable gives it, and it is an identity. An enum is a closed record whose cases are all unit, `union { Open, Closed }`; the panel shows it as a dropdown.
- A creator type whose value is a plain named use is an alias.
- `set_types` (`ResourceTypesIntent`) replaces a resource's declarations and is guarded by `EditExpectation.types`, so a type field edit and its declarations commit together; a create sends them in its record. Commit validates every declaration a stored use reaches (no type parameters, the owner is this resource, closed cases and their parents agree; a used invalid declaration is a new misfit) and drops declarations nothing reaches.
- The view's checked catalog is the code catalog plus saved content declarations, read through the query graph. Engine admission checks an artifact against the code catalog plus the declarations it carries.
- A custom type that is gone is an error type built from what exists: the catalog answers its id with an empty concrete record, and `definition(id)` answers `Unavailable` with `content_type_missing`. Its holders' old fields become unknown fields, which `FitOf` reports.
- `Ref<Npc>` in a type position is a plain `TypeUse`, `named(ContentReferences.Source, [Npc])`, the shape KSP gives a Kotlin `Ref`. Every creator reference is a link of one framework contract, `ContentReferences` (`Source` and `Target`, both `Many<Resource>`, `Target` with `CLEAR`), which formula references share; there is no per location contract and no `RelationId` variant. The target must be a resource type: `Ref<Int>` and a `Ref` to a content record are refused as declarations. A `Many` link may sit anywhere; a `One` link still may not sit in a collection. The target is never authored on (`LinkTarget.opposite` stays absent) and lists the holder as a usage; a rename writes nothing.
- A link target may leave a generic resource's arguments open (`Ref<Board<*>>`, a star target, node 1b). A formula reads through it like any link: `pin.board.name` reads a field every board has, and a field whose type holds the open argument (`pin.board.rows` on `Board<V>`) is `formula_open_member`.
- Deleting the target clears the link by where it sits: a list item is removed, a nullable reference becomes `null`, and any other reference becomes `unfilled`, so the completeness check blocks publish until it is fixed.
- A link slot follows the value's own stored type: a kept value that no longer fits its position keeps its links until a creator fixes it.
- Formula text names types and never declares one (`formula_inline_type`); declarations come from the type picker. A `Definition<Type>` named as a type must hold a plain type; one holding a formula is `formula_type_not_plain`.
- The type picker is a custom editor for `Type` through the existing presentation mechanism. It and Kotlin fields of type `Type` arrive in layer 2; layer 1 has the `Type` scalar and its binding, which `Definition<Type>` needs.

### Changes fields

An update field is `Var<Changes, C>`. Reading the field captures its address and inputs without running any writes. At submission the checked expression determines whether the caller waits, including guards in branches that prediction skipped. The realm resolves the current field and runs the lines in order. Later lines see earlier writes. A failed requirement discards the entire set of writes.

Generated leaf calls can suspend. A missing row suspends the caller until its demand is covered. A known absence supplies the declared default where one exists. Only the selected branch records dependencies. An effectful caller resumes at its read and never repeats an earlier effect. A pure calculation validates its earlier reads again before publishing.

```
quest.coins += 50
quest.stage = forge_sword
if (quest.coins > 100) quest.rank = gold
club.members.forEach { it.reputation += 5 }
```

A `let` keeps a value for the lines below it. Every `let` at the top level of the field also goes on to the entry's links, under its name (decided 2026-12-27). Its `refused` links do not get it, since a refused change made nothing. So an entry can hand on what it made, or what it was about to drop:

```
let title = club.title
let crew = club.members
club.drop()
```

The links then know `title` and `crew`, and no longer `club` ([stored-data.md](stored-data.md#what-is-dropped-leaves-the-chain)). When a link uses a value that only the realm can decide, the chain waits for the realm first. Designed, not built: in V1 and in the chain pull requests a `let` stays inside the change, and nothing leaves the chain.

`Settable` members come from `stored()` declarations and their keys fill from scope. Change operators are plain stdlib provider functions; the operations they produce are in [stored-data.md](stored-data.md#change-operations).

Assigning inside a verdict or another pure field is a type error. Update fields may set and update stored values only, never world actions such as giving items; those stay explicit entries. The change operations and transactions are in [stored-data.md](stored-data.md). A `Changes` field is also the only place that can [make](stored-data.md#making-one) or [drop](stored-data.md#drop) a thing.

### Link fields as queries

A link field that only names entries, and is no link of a chain, can be a `Var` like any other field (decided 2026-11-06 in the layer 17 rough design). Plain mode picks links by hand, as before; formula mode is a query that returns references, evaluated by the realm at publish (`PublishScope`), as book `instances` are. While editing, the panel shows the links the query finds. At publish they become ordinary edges, so a new entry on the page joins on the next publish, and they pass the same link checks as hand picked links, relays included ([book-composition.md](book-composition.md#2-inlets-and-outlets)).

```kotlin
val during: Var<Set<Ref<RunningAudience.Steps, StepEntry>>, PublishScope> = Var.Value(emptySet())
```

```
page.elements.filter { it is StepEntry }                                             // every step on this page
book.pages.flatMap { it.elements }.filter { it is OptionDialogueEntry }              // every option dialogue in the book
book.pages.flatMap { it.elements }.filter { it is DialogueEntry && it.name.startsWith("smith_") }
```

- `book` has the book's own members, such as `pages`, next to its variables. `page` is the element's own page, with the fields of `Page` (`LibraryModel.kt`): `name`, `chapter`, `elements`.
- The result type is checked, so a query that can return something other than the field's target type is a type error; `is` narrows it.
- Only values fixed at publish can be filtered. A `Var<RichText, PlayerContext>` speaker differs per player, so "speaker is the smith" works only on a plain value or a link.

## Formula contexts

A context is a plain Kotlin interface whose properties are the scope values a field gets. KSP turns `C` into the field's `scope` call. The generated accessor fills the context from the scope it is read on:

```kotlin
interface InteractionContext { val engine: Engine } // what else is in scope comes from the inputs and the entries before
interface PlayerContext : InteractionContext { val protagonist: Protagonist }

interface ShopItemContext : PlayerContext { val item: ShopItem }

val text = text()   // on Triggered<E>, which knows the chain and its protagonist
```

Inheritance lets a formula written for a wider context fit a narrower one. `Var<T>` without a context gets only the surrounding scope.

Core defines every context. Capability modules define none: engine values are generated readers of mirrors, and names such as `minecraft` are top level providers. So contexts stay engine neutral. Extensions extend a core context.

| Context | Used by | Provides |
| --- | --- | --- |
| `InteractionContext` | Fields of an entry in a chain | `engine`, the entry's inputs, and what the entries before it gave. It promises no `protagonist` |
| `PlayerContext` | Fields read for one player | `InteractionContext` plus that `protagonist` |
| `PublishScope` | Fields evaluated by the realm at publish (book instances) | Pure values only |
| `TypeScope` | `Var<Type, TypeScope>` type fields | Pure values only; types in scope |
| `DefinitionScope` | A `Definition`'s value | The definition's surroundings |
| `BookContext` | A book's `condition` ([book-composition.md](book-composition.md#6-conditions)) | `protagonist`, `engine`; book variables through scope |
| `MigrationScope` | Migration inputs ([migrations.md](migrations.md)) | `old` |
| `AudienceContext` | The criterion of an [audience](live-data.md#audiences) | `protagonist`, `engine`, and `considered`, who can take a place |
| `EventContext<E>` | The condition and cancel of an [event entry](events-and-handlers.md#event-entries) | `InteractionContext` plus `event: E`, whose fields can also be read by their own name, such as `location` for `event.location` |
| `VariableContext<T>` | The condition and changes of a [variable event](stored-data.md#reacting-to-a-variable) | `value`, `previous`, and the variable's keys by their names |
| `RequirementScope<T>` | A [requirement](stored-data.md#requirements) | `value`, `previous`, the variable's keys by their names, and other stored variables |
| `DeadlineScope<T>` | The deadline of a [deadline event](stored-data.md#waiting-for-a-moment-in-a-variable) | `value` alone |
| `DeadlineContext<T>` | The changes of a deadline event | `value`, and the variable's keys by their names |
| `CalendarContext` | The changes of a [calendar event](stored-data.md#running-on-a-schedule) | `scheduled` alone |

In V1 `InteractionContext` still promises a `protagonist`. Built and not merged: `InteractionContext` without one, and `PlayerContext` for one player. Variable and deadline events use that one. They work for a variable of a player and for one that everyone shares. For a shared one there is no player, so reading `protagonist` in their condition or changes is an error. Designed, not built: the keys of a variable by their names in `VariableContext`, `DeadlineContext` and `RequirementScope`, and other stored variables in a requirement. See [the build graph](build-graph.md).

`chain` in the context of a function, as [book-composition.md](book-composition.md) uses it to say that a value is worked out for each run, is designed and not built.

In formulas the protagonist is named `protagonist`, matching the engine neutral identity.

`protagonist` is an ordinary value of a chain ([events-and-handlers.md](events-and-handlers.md#protagonist-is-an-ordinary-value)). An entry whose handler needs a player has it as an input, so the fields of such an entry can be `PlayerContext`. `coins` in a chain without one is an error, and `victim.coins` is the explicit form. A variable, live value or function named alone takes each key from what has the name of that key: first from the place of the formula, then from what the formula remembered, then from a field of its own event, then from the chain. The formula remembers which entry of the chain gave the key, so an entry or input added later never changes whose coins it reads. Built and not merged.

There is no context for a group. A party is a value like any other, and a field reads it by name: `club.members.sumOf { it.coins }`.

## dynamic(): what content means to the type system

Each resource and entry type has a `dynamic()` hook. It says what its content means to the type system, through these builders:

| Builder | Says |
| --- | --- |
| `bind(XBind.T) { draft -> }` | Derive a type parameter from content |
| `scope(field) { resource(name, id) }`, `scopeContents { }` | What one own field's formulas, or my contents, can see |
| `exports { value(field) }` | What others get when they name me |
| `produces(links) { field(name, type) }` | What an entry gives the entries behind it, for each field with links |
| `takes(inputs)` | The inputs that every link into the entry fills in (built, not merged) |
| `stored(default, requirements)` | Stored data shapes, visible without an engine. The key comes from the type of the resource |

An entry will also say what it takes away. That is designed, not built.

`dynamic()` does not declare which sources must run, derived relations, capability needs, or cross resource diagnostics.

### One form for code and content

Static Kotlin declarations compile through KSP to the same builder calls as generated defaults, so the realm sees one form:

- What an entry declares with `@Produces` on a field with links becomes a default `produces(links) { field(name, type) }`.
- A Kotlin `Stored` value with `@Key` fields becomes a generated `stored(...)` call. Creator blueprints (`Variable`) use the same builder.
- `Settable` members and readers such as `quest.stage(protagonist)` are generated from `stored()`.
- A Kotlin `Live` value becomes a generated `live(...)` call, which generates a read only reader by the same rule ([live-data.md](live-data.md#reading-a-mirror-in-a-formula)).
- Names come from types (fields, cases), `scope` and `stored`. Implementations come from static Kotlin functions:

```kotlin
fun <S : Enum> Quest<S>.progress(stage: S)
```

Content names such as quest stages are enums through `bind`.

### bind

`bind` derives a generic parameter of a resource type from that resource's content. KSP generates `XBind` for every concrete generic resource type, with one handle per type parameter (`BookBind.V`); the handle carries the parameter's `BindKey` and the draft its block reads. An extension registers a bind in its `DynamicProvider`, and registration runs when the extension loads, on the realm and on every engine, like presentations:

```kotlin
override fun Dynamics.register() {
    bind(BookBind.V) { book ->
        val variables = book.variables.orNull() ?: return@bind
        variables.items().orNull().orEmpty().forEach { item ->
            val variable = variables.item(item).orNull() ?: return@forEach
            val name = variable.name.orNull() ?: return@forEach
            val type = variable.type.orNull() ?: return@forEach
            field(name, type, hasDefault = variable.default.orNull() != null)
        }
    }
}
```

- **Registered bind decides:** registering a bind marks the parameter derived (`TypeParameter.derived`) before any catalog is built, so a derived parameter has no picker; a parameter without a bind stays creator picked through `TypeSelection`. Only the artifact that declares the type may bind it. Load rejects `bind_foreign_type`, `bind_unknown_parameter` and `dynamic_registration_failed`; two binds for one parameter are reported at load as `duplicate_bind` naming both, and both stay registered, so the parameter stays derived and each resource answers `derived_type_conflict`.
- **Choices only:** a derived argument is never stored. The configuration holds only the creator's choices, and the catalog asks for the resource's type through `typeOf(resource, selection)`, which resolves each derived argument to `derived(resource, key)`: a content id with revision 1, reaching the catalog overlay through a query and never saved (see [Members and providers](#members-and-providers)).
- **Reads:** the block reads its resource through the type the creator's choices give, with derived arguments left open, so a bind never needs the type it computes; the draft reads every field whose type holds a type parameter as unavailable. A bind may read other resources, as `EmbedBook` reads the embedded book.
- **Creating:** a new resource is prepared as itself, with its id (`PreparationTarget.resource`), so a field whose type holds a derived parameter starts with its declared starting value before the content that decides the type is filled in. A Variable Event starts with `condition` true and no changes, and asks only for its variable.
- **Recompute:** the realm runs a bind in the query graph (`DerivedTypeOf`), so an edit reruns only the binds whose reads it changed and changes the definition behind the same id; nothing is written back, and `FitOf` reports values that no longer fit the derived `V` as `value_mismatch`. Every catalog the realm builds over a set of resources, for commit, planning and operations, runs the same binds.
- **Failures:** a bind that throws (`derived_type_failed`), loops through itself (`derived_type_loop`), conflicts, or has no registration left (`derived_type_missing`) is a finding on the resource and on every use of the type, and blocks publish. A resource is never refused because its own bind fails, so the creator can still fix it in the panel; a new use of a failing derived type is refused, as a new use of any missing type is.
- **Engine:** an engine runs no bind. Publication carries each derived declaration the content reaches, and engine admission answers `derived(resource, key)` from the declarations the content carries, like a creator declaration.

The generated book entry type is also a live `bind`, not a publish step.

`dynamic()` runs over a KSP generated content view of raw data, `XDraft`, never the real entry class. Each field is a value, missing, or invalid, so a broken field only drops its own members.

### scope and exports

Scope has two directions:

- **Inward**: `scope(field) { }` aims at one own field, such as `scope(TalkFields.text) { }`, and `scopeContents { }` aims at my contents. Neither aims at all fields.
- **Outward**: `exports { }`, for every resource. The generated default exports its fields, `stored()` values and bound types.

Which siblings a container makes visible is the container's own code, not a fixed realm rule. The book puts `book`, its elements by name and its imports into `scopeContents`, and exports its variables per instance. Book scope and chain context (from upstream `produces`) arrive as `scope` contributions, while `C` stays the entry's own static scope.

A scope block says names with `resource(name, id)`, and builds a level from a list with `each` and `include` (decided 2026-11-26):

```kotlin
each(PageDraftType) { page ->
    scopeContents { each(PageFields.elements.bind(page.id)) { el -> nameOf(el) } }
}
each(BookDraftType) { book ->
    scopeContents { each(BookFields.pages.bind(book.id)) { page -> include(page.target) } }
}
```

- **`each(list) { item -> }`** runs its block per item on its own. Over a list of the resource the hook runs for, adding, removing or renaming one item runs only that item's block again; over another resource's list every block runs whenever the hook does. An item whose value is unavailable says nothing, so a broken field drops only its own item.
- **One level deep:** the block's receiver (`ItemScopeBuilder`) has `resource` and `include` and no `each`, so the type rules out nesting. A list inside each item still works through a plain `read` and loop, which reruns that one item's block. When the inner list is another resource's contents, as a book's pages are, `include` keeps it per item.
- **`include(owner)`** makes the level also hold every name `owner`'s contents level holds. The book includes each page instead of walking its elements.
- **Failures:** a hook that throws outside an item block adds nothing from that hook; an item block that throws drops only that item. Each is one `dynamic_failed` finding on the resource.
- **Recompute:** the realm keeps what each resource root and each list item said as a row of one derived table, and indexes the rows by (level, name), by (level, resource) and by level for includes. A lookup reads one index row per level it visits, so a name changed elsewhere in a level reruns no formula and no hook.

## Lookup order

Names resolve innermost first:

1. Lambda levels
2. The context's values (`C`)
3. Each container, innermost first: the element's own `scope(field)`, then its page's `scopeContents`, then its book's `scopeContents` (which includes the book's imports)
4. Top level providers, such as `now` and `minecraft` (decided 2026-11-04); `minecraft.item.diamond` is a [domain](domains.md)

The page level holds that page's elements and the book level includes every page, so it holds all of them, and the same page wins. A level's own names and the names of every level it includes are one level: two entries for one name there are an ambiguity error at the use site with a quick fix that qualifies by page (`village.spawn`), whichever level each came from. Element names need no uniqueness check.

What an entry gives is read through that entry: with `produces(links) { field("chosen", Chosen) }` on `smith_question`, a formula behind it reads `smith_question.chosen.index`. The checker gives each such read a context slot of its own, filled from the chain, so `C` names no chain. The short form `chosen.index` (decided 2026-11-04) walks the links backwards from the entry holding the formula. The entry's own inputs come first. Otherwise one producer fills `entry`; no producer falls through to normal lookup. Two producers, or a producer and a container element with the same name, are an ambiguity error at the use site with a quick fix that qualifies. A saved formula remembers its producer, so adding a link or an element never changes what it means. Reading a producer that only some ways pass is an error, and the fix adds an [input](events-and-handlers.md#inputs-and-values) where the ways come together. Inputs, that error and its fix are built and not merged. In V1 such a value reads as nullable.

### Names

Any name is allowed, Kotlin style. Identifier like names (Unicode letters, digits, `_`) are written bare; anything else uses backticks:

```
`Dragon Quest`.stage
```

`Element.name` is used directly. Variable, instance and import keys need only be non blank and unique per scope level. A name in a formula that resolves to a content resource is stored as a `FormulaReference`: the text range of the name in `source` and an ordinary typed link to the target. Formula references are links like any other, so they reuse the existing machinery:

- **Rename** writes nothing. `DisplayFormula` returns the text with each reference shown under its target’s current name, plus the old and displayed ranges. The editor tracks those ranges as the creator types. For example, if two ferry stops swap names, changing a fare in the same formula keeps both stops bound to their original resources.
- **Delete** follows the `ContentReferences` `clear` policy, as for a content `Ref` field: the reference's target empties, the formula is sealed to the text the creator last saw, and the name counts as unbound with an error finding (`formula_deleted_reference`, "`bonus` was deleted") that blocks publish.
- **Usages** and reruns come from the existing `Incoming` input and the query graph, with no separate index.
- **Binding** uses resource IDs and, for sequence outputs, the producing entry and output name. The editor states which references survived the edit and where they now appear. The realm verifies them against the saved formula and binds new names in the working state. `ExplainFormula` returns diagnostics and typed ranges for hover, including the producer when known. Fill down in the table of incoming links copies a formula only to links that are still open, and the names in the copy bind anew on each link (built and not merged). All ranges count UTF-16 code units. A name that resolves to nothing gets no reference and shows the usual unknown name error; two matches stay an ambiguity error with no reference. The commit that later makes such a name resolve saves its reference in the broken formula, under the commit lock and against the proposed state; formulas still being edited are never written, and checks never look a name up by text.

Only names that resolve to content resources become references. Local names, provider functions and catalog types stay text: they are code, and renaming them is a code migration. Precedent: Airtable stores field ids in formulas and shows field names.

## Members and providers

Members on types come from code per type, like presentations: a KSP generated `XFormulaProvider`, loaded by `GeneratedProviderLoader`. Static members are plain Kotlin functions in it; the signature is the declaration and the parameters are its needs. Dynamic members come from content through `dynamic()`. Defaults are the fields.

```kotlin
// A capability declares its formula functions as an interface;
// each engine implements it (PaperPlayerFormulas), and KSP checks completeness.
class PaperPlayerFormulas : ... { ... }
```

Every named type has a `TypeDefinitionId` (type id and revision). Kotlin catalog types use `declared(uuid)` with their code revision; builtins use `qualified(namespace, name)` with revision 1; cases without their own annotation use `member(owner, name)` (see [Unions and errors](#unions-and-errors)); types declared by content use `content(resource, key)` with revision 1: the resource whose `types` list declares the type (from a `Definition<Type>` value, any position inside it, or a type argument) and its generated key, or, in a use only, a field key that means whatever that field holds (see [Type fields](#type-fields)); a `bind` derived type uses `derived(resource, key)` the same way. A content type changes through publication and content migrations, never through its revision. The checked catalog takes content definitions from the query graph.

Inline types are content types too: a record or union written in a type position without a name is a full `TypeDefinition` with any representation, identified by its generated key on the declaring resource, so every field keeps a required `declaration_owner`. Two inline types that look alike are different types (nominal); share one through a creator type. Expression formula text names types but cannot declare an inline type (`let x: record { gold: Int } = ...` is `formula_inline_type`), because text has no stable key; a type field or a type argument can, because its declarations sit on the resource's `types` list. Only function types are structural and have no id.

### Standard library

The standard library is ordinary providers written in Kotlin, with `FormulaFunction`s generated by KSP like any extension's. It is not generated from `operations.yaml`: formulas have one checker and one interpreter, both in Kotlin, so there is no panel parity to protect, and the expression signature kinds (`each<T,R>`, `partial<X>`, `maybe<X>`) do not fit formula signatures.

```kotlin
operator fun Int.plus(other: Int): Int = this + other
fun <T> List<T>.sumOf(f: (T) -> Int): Int = fold(0) { total, item -> total + f(item) }
```

Stdlib providers may call the existing Kotlin portable kernels (`sdk/typewriter-api/.../expression/operations/`, for example `PortableNumberKernel`, the regex matcher) as a library where their rules matter, such as regex step budgets. Text functions (`length`, `substring`, `indexOf`, and the like) count code points, as the portable text operations do, by calling the portable kernel instead of Kotlin's UTF-16 `String` members, so a creator gets the same answer in formulas and rules. Text positions inside formula source are a separate, internal matter and count UTF-16 units (see [WatchFormula](#watchformula)). Each catalog scalar is the Kotlin type KSP maps it from, and arithmetic is checked (see [Exceptions](#exceptions)).

A provider declares an ordered value as `T : Comparable<T>`. Codegen turns that bound into `Ordered`, which the checker accepts for every type that has a `compareTo` of its own kind, so `max`, `clamp` and `sortedBy` work wherever `<` does. A code type gets such a `compareTo` only when its Kotlin type is `Comparable` to itself, which codegen checks.

`follow` walks from one thing to the next (accepted 2026-12-27, not built). It is given the next one, or a list of them, and answers everything it can reach, each once:

```
guild.follow { it.overlord }                                   // every guild above this one
camp.owner.follow { camp.trusts(it) }.contains(protagonist)    // trusted by somebody who is trusted
```

A circle ends by itself. The start is in the answer only when something leads back to it. Nothing is stored, so there is nothing to keep up to date.

Units and formatting are ordinary providers through existing sugar (`5.seconds` is `val Int.seconds: Duration`, `format`). PlaceholderAPI is planned as a provider function `context(engine: Engine) fun papi(name: String): String`, backed by a `Tick` mirror where it is used. It is not built, and such a function is refused until a provider can take more than `FormulaCall` in `context(...)`.

## Book

A `Book` is a `Resource` (v1 `LibraryModel.kt`), not an entry. It carries the variables, the instances and the imports. Only `condition` is in V1. Variables, instances, imports and copies are node 13 and not built. Decided 2026-11-05 in the layer 13 rough design.

```kotlin
data class Book<V : Record>(
    /* library, title, icon, color, tags, pages */
    val variables: Map<String, BookVariable> = emptyMap(),
    val instances: Var<Map<String, V>, PublishScope> = ...,
    val imports: List<Import> = emptyList(),
    val condition: Var<Boolean, BookContext> = Var.Value(true),   // one book in 4, instance paths in 31a
) : Resource

data class BookVariable(val type: Var<Type, TypeScope>, val default: Var<*, PublishScope>? = null)
```

### Variables

Each variable is a type with an optional default, with its key rules among the field rules of a book (`BookDefinition.rules` in `BookSdkProvider.kt`). Book variables hold per instance values and per instance functions. Entries will read them through `scopeContents { value("book", V) }`, where `value` in a scope comes with node 13; `book` also has the book's own members, such as `pages` ([Link fields as queries](#link-fields-as-queries)):

```
text = "The ${book.town.name} board has work for you."
amount = book.reward     // context(protagonist: Protagonist) () -> Int, protagonist filled from context
```

### Instances

`Book<V : Record>` is generic and never names a concrete variables type. `V` is the record type the realm derives from `book.variables` through `bind`:

```kotlin
val instances: Var<Map<String, V>, PublishScope>
// Bounty board: BountyBoardVariables { town: Town; reward: context(protagonist: Protagonist) () -> Int }
```

Plain mode is the normal map editor whose values are real records (one field per variable, the right editor, checked by `FitOf`). Formula mode generates the instances, so there is no separate formula field:

```
towns.associate({ it.id }, { BountyBoardVariables(town = it) })
```

`associate` is not in the standard library yet.

A book's instances are its listed instances plus every `New` embed of it ([book-composition.md](book-composition.md#3-the-embed)). A book with none of either has one root copy with an empty path. A variable without a default must be filled by every instance, or publishing is blocked. A failing instances formula also blocks publishing.

### Copies at publish

Node 13 owns instance copies. [Configuration sets](configurations.md#publication-and-evaluation) remain shared resources. A configuration use follows the consuming instance’s owner chain and slot. The formula name `inherited` resumes below the current contribution for that field, while `book` identifies the current instance. Test two instances of the same book with different values and one shared formatter. Neither instance may reuse the other’s evaluated answer.

Publishing makes one copy of every resource a book owns, per instance (decided 2026-11-05). Each copy is its own entry, so handlers, `Candidate<E>`, links, and stored data need no special code. The compiled key exists today and always has an empty path:

```
CompiledResourceKey(source = give_money, context = ["riverside"])
```

Copies are thin (decided 2026-11-06). What differs between copies is only the identity and the `book` record; the authored fields are identical, so the data is stored and decoded once:

```
// compiled form: one payload, the copy paths beside it
CompiledResource(source = give_money, value = ..., copies = [["riverside"], ["hilltop"]])
// an edge inside the book is stored once and applies in every copy
CompiledEdge((talk, SameCopy) -> (give_money, SameCopy))
// a reference leaving the book keeps its target
CompiledEdge((talk, SameCopy) -> (some_tag, []))
```

The engine decodes each payload once and makes a shallow copy per key: a new object whose fields point at the shared values, so `entry` in a handler still means one copy. Two kinds of leaf depend on the copy and are rebound at load, each as its own small object (decided 2026-11-06):

- A formula that reads `book` is bound to that copy's book record. The realm types every formula, so it marks these in the compiled form.
- A link is built from the published edges, as `CompiledResourceKey` targets. The authored `Ref` holds only a `ResourceId` and cannot name a copy, so the engine never reads links from it.

Leaves that do not depend on the copy (no `book` read, a link leaving the book) stay shared. Passing the copy at call time instead was rejected: it would put the copy into every formula context and every `fire` call.

- `book` in a copy reads that instance's record.
- An entry identity in stored data is source plus path, so stored data is per instance automatically.
- A variable's copy is its own identity: `bounties_done(variable = (bounties_done, ["riverside"]), protagonist = ann)`.
- A `Definition` is copied too, and is the same everywhere unless it reads `book`.
- A link from another book is not allowed. Books connect through inlets, outlets, and embeds ([book-composition.md](book-composition.md)).

Instance changes follow [migrations](migrations.md#books): the map key is the instance key, and renaming one moves its stored data.

### Imports

A book can use nothing of another book unless it imports that book (decided 2026-12-28). This is strict and covers every use: a name in a formula, a link, a type, a key, and any field that selects a resource, with the pickers and the search that offer one. It keeps the check of a book small, tells which books a server needs together, and keeps connections easy to follow. In V1 formulas already stop at their own book. Links and pickers do not, which is a mistake: the list of imports and the check are built together, first in node 13, where this section is being designed again.

Decided 2026-12-28, not built and not in the shape below yet:

- An import names **a book or a tag**. A tag brings in every book that has it. Books and tags can also be **excluded**.
- Imports **do not pass on**. When Dragon imports Party, and Party imports Guild, Dragon still imports Guild itself to use `club.guild.bank`.
- Two books **may import each other**, each with an import of its own.
- A **configuration set** is in no book, so it has its own list of imports.

`imports` brings other books' exports into the book's contents scope. An import is `Import(book, alias: String? = null)`, named by the book title by default. An import exposes everything the other book exports. With several instances the caller picks one like a field:

```
bounty.riverside.bounties_done > 2   // several instances
bounty.bounties_done > 2             // one instance: left out
```

### Not proven

- Picking by name needs the instance keys while checking. In formula mode, that means running the formula while editing.
- Thin copies: a generated shallow copy in the decoder (`NativeBindingRegistry`), and the real size per entry. Estimated for 200 entries in 50 towns: about 20 MB as full copies, about 2 MB thin. A benchmark in the layer 13 build settles both.
- A rename in formula mode looks like a remove and an add, so only the migration's question can tell.
- The path is a list, but this design only uses one segment.

## Definition

`Definition<T>` is a shared named value of any type, shared by all instances of a book:

```kotlin
data class Definition<T>(
    val name: String,
    val value: Var<T, DefinitionScope>,
) : StaticEntry
```

`T` is the resource's own type argument in its configuration, chosen with the existing type argument editor; there is no `type` field and no `bind`, since a creator chooses `T`. Changing the type uses the existing `PreviewTypeArgumentChange` and `PrepareTypeArgumentChange` repair preview, which shows what happens to the current value before the change is confirmed. A configuration argument stays a `TypeUse` (`ChosenArgument.type`), so it can be a function type or name a declaration on the resource's own `types` list, like any type value. Typing a type as text (`record { gold: Int }`) is another input of the type picker that parses into a `TypeUse` and its declarations; no formula is stored. Its `dynamic()` does `exports { value(DefinitionFields.value) }`, so it is visible by name through the book's contents scope and to other books through imports.

- **Functions**: a definition whose type is a function type. The text is the body with the parameters in scope. There is no separate function entry type.

  ```
  Definition "is_veteran" type: context(protagonist: Protagonist) () -> Boolean
  value: protagonist.quests_done >= 10
  ```

- **Functions about a party** are the same. `members`, with `club: Party`, is read as `club.members`. Designed, not built: it needs a [variable as a type](stored-data.md#one-value-or-the-thing), `.all` on a variable, and [one way to call](#one-way-to-call).

  ```
  Definition "members" type: (club: Party) -> List<Protagonist>
  value: party.all.filter { it.value == club }.map { it.protagonist }
  ```

- **Creator types**: a definition whose type is `Type`. Exported `Type` values become type names in scope; record types get a constructor.

  ```
  Definition "Energy" type: Type value: record { amount: Int, since: Instant }
  Energy(amount = 3, since = now)
  ```

Copy is a plain generated function (Kotlin data class `copy`; for creator records produced like the constructor, parameters defaulting to current values).

## Unions and errors

There is no error specific mechanism. A record has one of three forms:

```
struct RecordRepresentationTemplate { fields: [FieldDeclaration] = 0; form: RecordForm = 1; }
enum RecordForm { concrete = 1; open = 2; closed: ClosedCases = 3; }
struct ClosedCases { cases: [NamedTypeTemplate] = 0; }   // declaration order
```

- **Open** (Kotlin `interface`, `abstract class`): anyone adds subtypes through `parents`, and `when` needs `else`.
- **Closed** (Kotlin `sealed`, Kotlin `enum class`, content `union`): the parent lists its cases in order; `when` is exhaustive over that list and `concreteForms` returns it. An enum is a closed union whose cases are all unit; the panel shows a dropdown for it, and `enum.cases` and `enum.from_name` work on it. `RepresentationTemplate.enumeration` and `DataValue.enum_case` are removed; an enum value is stored as `named(actual_type = Door.OPEN, unit)`.
- A case without its own `@TypewriterType` (an enum entry, an unannotated nested sealed subtype) gets `TypeId.member { owner: TypeId; name: string }`, anchored to its parent's id instead of its Kotlin name.

Unions are closed records (Kotlin sealed interfaces, creator `union` types). Values carry their concrete type (`NamedValue.actual_type`), so `is`, smart casts and `when` narrow. The polymorphic editor and `concreteForms` already handle them.

```kotlin
sealed interface NpcLocation
data class Spawned(val position: Position) : NpcLocation
data class NotSpawned(val npc: Npc) : NpcLocation
```

```
when (npc.location) {
    is Spawned(position) -> (position.distance(protagonist.position) ?: 99.0) < 10
    is NotSpawned -> false
}
```

- Type text uses one keyword form per declaration: `record { gold: Int, xp: Int }`, `union { Spawned(position: Position), NotSpawned }` (an enum is `union { Open, Closed }`), `Ref<Npc>`. Bindings use `let` everywhere: `if let quest = ... { }`, `when (let loc = ...) { }`.
- Unrelated types are wrapped; there is no ad hoc `A | B`.
- An unhandled union is a panel type error with quick fixes. `when` over a closed union is exhaustive against its case list, and live checks flag it when a case is added; an open type needs `else`.
- `T?` stays the catalog nullable; `?.`, `?:` and `if let` work on null. A condition narrows only a name tested with `is`, inside that `if` or `when`. `killer != null` does not narrow yet. That a condition on a link narrows the values of that link is accepted and not built.
- Several return values are named results, an inline record type declared in a type position: `record { gold: Int, xp: Int }`, read with `let (gold, xp) = ...`.

### Exceptions

Arithmetic is checked: overflow, division by zero, a non finite float result, and a narrowing conversion that does not fit (`toInt()`) fail the evaluation instead of wrapping, as in Swift and Rust debug builds. Stdlib operators use the exact JVM operations (`Math.addExact`) and the portable kernel's `finite()`. A provider that throws, a checked arithmetic failure, or hitting the recursion limit fails one evaluation:

```kotlin
sealed interface Evaluation<out T> {
    data class Value<T>(val value: T) : Evaluation<T>
    data class Failed(val at: ValueLocation, val reason: FormulaFailure) : Evaluation<Nothing>
}

sealed interface FormulaFailure {
    data class ProviderThrew(val message: String) : FormulaFailure
    data object Overflow : FormulaFailure
    data object DivisionByZero : FormulaFailure
    data object NotFinite : FormulaFailure
    data object RecursionLimit : FormulaFailure
    data object StepLimit : FormulaFailure
    data object NoTime : FormulaFailure    // nothing runs yet, as while it is written; not an error
    data object NoRun : FormulaFailure     // the same for a roll
    data class Cycle(val through: List<ResourceId>) : FormulaFailure
    data class Unfilled(val at: ValueLocation) : FormulaFailure
    data class Duplicate(val at: ValueLocation) : FormulaFailure
    data class NoValue(val because: Because) : FormulaFailure // a live value or report that does not exist now; see live-data.md
    data class Dependency(val on: ResourceId) : FormulaFailure
}
```

| Field kind | On failure |
| --- | --- |
| Text | Shows a fallback |
| Verdicts and conditions | Count as not met |
| `Changes` | Not applied |
| Other values (`reward: Int`, records) | The step that uses the value does not run |
| A pure formula the realm evaluates (a `Definition`) | Error finding that blocks publish, since the engine would fail the same way |

The engine reports every failure with its location so the panel can show it.

## Type checking

Checking is local and bidirectional, as in Kotlin, Swift and TypeScript:

- The field's `Var<T>` pushes the expected type down into the formula. Function typed fields check their body against the result type with the parameters in scope.
- Expressions infer their type up: `let needed = 5 - x` is `Int`.
- Generics are solved per call from the arguments plus the expected type; lambda parameters come from the function's parameter types.
- The order of the arguments does not matter. A type parameter becomes the widest type given for it, so `pick(npc, entity)` and `pick(entity, npc)` both solve `T` as `Entity`, with a receiver counted as an argument. Two unrelated types stay an error, since there is no search for a parent they share. So does a wider argument where the expected type is narrower, and an `Entity` beside a `List<Npc>`, because type arguments are invariant.

Generic provider signatures are the checker's internal Kotlin model in the shared formula interpreter, never a contract. The checker uses the catalog's own forms: `TypeUse` for a type, and `TypeTemplate` for a signature, whose type parameters are solved per call in a map, and each provider function becomes a KSP generated `FormulaFunction` (name, type parameters with bounds, context parameters with the receiver first, parameters, defaulted parameter names, result, and an `invoke` that calls the Kotlin function). A `where` clause is extra bounds. A call unifies the context and argument types to solve the type parameters; the panel only receives closed results (`result_type: TypeUse`, diagnostics, hover and completion text with type parameters filled in), and an unsolved variable is a "cannot infer" diagnostic. Function types stay non generic, as in Kotlin. In provider signatures KSP names a single unnamed function type parameter `it` and rejects unnamed ones when there are two or more.

Name rules:

- **Fields are functions.** A record field is a function with no normal parameters whose first context parameter is the record: `name` on `Npc` is `name: context(npc: Npc) () -> String`. KSP types and content records both generate them.
- **Calling versus referring is decided by the expected type.** Where a function type is expected, a name is the function value (`members.sumOf(book.reward)`); elsewhere it is a call with context filled from scope (`book.reward` in an `Int` field). There is no `::` syntax. `members.filter(.is_veteran)` is shorthand for `{ it.is_veteran }`.
- **Overloads:** among same named functions that fit, the most specific context wins, receiver included (`distance(npc: Npc)` over `distance(entity: Entity)`); with equal contexts the most specific arguments win, whatever the parameters are called; with those equal too, a plain function wins over a generic one. This compares the declared types, not what the call solved them to: a `T : Entity` counts as any `Entity`. Among functions still equal, the one that takes each number literal as the type it has on its own wins, so `10.seconds / 3` divides by an `Int` though `Long` and `Double` fit too; a tie is an ambiguity error with a quick fix. A generated function and a provider with the same context type stay the Open provider override question.
- **Domains:** after real members, any name on a `Domain<T>` calls `T`'s constructor with that name and records the use for the domain check ([domains.md](domains.md)). The checker reads no game data, so the call is pure and engines bind it without `KnownIds`.
- **Type names:** catalog types by source name (the Kotlin class name, never the display name), content types by definition name through scope; scope hides the catalog; two catalog types with one name are an ambiguity error, qualified by extension (`citizens.Npc`). Scalars use Kotlin names (`Int`, `Long`, `Float`, `Double`, `Decimal`, `String`, `Boolean`, `Instant`, `Duration`) mapped to `ScalarKind`; the width table belongs to the interpreter value model.
- **Qualified type names:** a qualifier is the declaring extension's artifact id with each part in camel case (`-`, `_`, `.` break words), leading parts optional: `typewritermc:conformance-base` gives `conformanceBase.Npc` and `typewritermc.conformanceBase.Npc`, `engine-core` gives `engineCore.Npc`. A short qualifier two extensions share is ambiguous only where written (the finding offers the full forms); a plain ambiguous name lists each type's shortest qualified form. In expressions a name in scope hides a qualifier; in type positions a qualifier always means an extension. An unknown qualifier is `formula_unknown_extension`; an extension without that type is `formula_unknown_type`.

There is no global inference, so errors stay local. Annotations are optional: `let x: Decimal = ...`. Checking runs as `check(formula)` in the query graph and is part of the formula interpreter that the realm and engines share.

## Live editing

### Query graph

The realm runs `dynamic()` and formula checks as a query graph with early cutoff, like rust-analyzer's Salsa, on the shared `TrackedGraph` (see [Interpreter](#interpreter)):

```
draft(resource) → dynamic(resource) outputs → scopeAt(field) → check(formula)
```

- Reads inside `dynamic()` (`ref.resolve()`, field reads) are recorded automatically. Realm checks and searches use the same graph, and stored reads (type plus partial key) are inputs too: a stored commit reruns what read it ([closed-beta-roadmap.md](closed-beta-roadmap.md), Decided).
- An edit reruns only what read the change.
- A rerun whose output equals the previous one stops propagation.
- Cycles (A binds from B's exports, B from A's) are detected while running as a **cycle group**: every query that reads another member, through one loop or several, so the whole group is found, not only the first loop met. Every member gets its own recovery value (an error and an error type), whichever member was read first; everything else keeps working. A group is cleaned as a unit, so an edit that never reaches it reruns none of it ([query-graph.md](query-graph.md#cycle-groups)).

Shape:

- **Inputs** come from the installed `AuthoringView`: `Resource(id) -> AuthoringRecord?`, `ResourceIds`, each resource's stored links, keyed by holder, endpoint and location, and the catalog. `LinkJudgements` judges each stored link on its own through the tracked reader, `LinksInto` files those judgements by the resource and endpoint they point at, and `FaultyLinksOf` folds the links of a resource that are broken or do not fit, for `FitOf`; per node `LinksAt` queries read only the judgements at their node and selection, which replaces a per view graph index. `LinkJudgements` is the only link judgement: outside a query, a view's facts, relation reads, search and publication read it per node through the view's graph, and a saved state replies with the `JudgedLinks` fold over it. Each view reads one graph for its whole life: the live graph while it is current, else a fork made from the live graph when first needed, or a graph of its own once the live graph was reset to another catalog; a live read a commit overtakes runs once more on the view's own graph. Staged views made one from the other share one graph that advances by each staged write.
- **Commits set inputs** where views are installed: `AuthoringViewStore.install` applies the same `AuthoringViewDelta` (upserted resources, removed resources, catalog lease) to the graph, so a commit needs no separate report of changed inputs. A full reload (`views.invalidate`) sets every input again; early cutoff keeps that cheap.
- **Derived queries:** each `InputIdentity` kind is a query, plus `checkRun(instance) -> FindingSet`, `dynamic`, `scopeAt`, `check` and `DerivedTypeOf(owner, key)`, what a bind computes. `CapturedAuthoringReads` keeps its API; each read is a query call, and it still records `EditExpectation`s for the commit guard.
- **Revision:** one per view install.
- **Finding currency:** the graph is the only rerun mechanism. `EditExpectation` stays the commit guard; a finding set's evidence is `CheckEvidence` (`checking.skir`): a `fact` holds one `EditExpectation`, a `scope` records what a name meant where a formula looked it up, and a `cycle` records whether a resource sits on a cycle of an acyclic relation's links: one entry stands for every link that answer climbed, however far from the resource. A reply judges each set against the view it describes: current when the set's catalog generation matches and every entry of its evidence still holds in that view's saved values, outdated otherwise (`FindingFreshness.kt` `judgedAgainst`). Only the realm judges a scope or cycle entry, since a name's meaning comes from extension hooks and a cycle answer from links far from the resource; an editor judges the fact entries and keeps the realm's answer for the scope and cycle entries. A reply judges first, then lists the sets with findings, an outcome other than finished, or an outdated status (`forReply`), so an outdated clean set stays listed. A check missing from a reply has no findings known: it is clean, or it has not run yet; publication status says whether checking still runs.
- **Publication** captures one saved view and runs every check on a fork at exactly that view (`evaluateCapture`), whatever commits since; each error finding blocks. The findings it shows are the runtime's sets judged for release: current only while the runtime holds them current and their evidence matches the captured view. A candidate is kept only while the current view is still the captured one; publishing a stale candidate answers `CandidateChanged`, and the next refresh prepares again.
- **`WatchFormula` overlay:** `graph.fork(working: OperationWorkingContext)` takes the panel's existing working context (saved observation plus unsaved upserts and removals, `resource_operations.skir`) and reuses base results whose inputs exclude the overlaid resources, like the staged view. On a new revision the overlay is applied to the latest saved view; only a saved change to an overlaid resource is a `stale_observation_error`.
- **Cancellation:** a new revision cancels running queries; each query call checks the revision and stops when stale.
- **Memory:** the realm's graph keeps every result it computed; it forgets none ([query-graph.md](query-graph.md#no-eviction)). An engine's graph forgets a result once nothing demands it, after the demand grace (decided 2026-12-04), since engine results are keyed per player and would grow with everyone who ever joined.

Exports follow bind (decided 2026-12-05): the engine runs no `dynamic()` hook. The realm compiler asks the view what each ready resource exports during the capture evaluation and publishes it with the compiled resource (`CompiledResource.export`, one value case holding a value path inside the resource, open to `stored()` values and bound types later), and includes it in the input fingerprint. Each copy of a resource points at its own copy. The engine reads a named `Definition`'s export from the published content (one input per resource beside its record), so a hot publish that changes only an export reruns only the readers that name the resource.

Compiled content carries each formula in its stored form (`Formula(source, references)` inside the `Var`), not a bound tree. The engine parses, binds and checks it with the same `runtime/formula` queries (`FormulasOf`, `CheckFormula`) against the published content, its catalog and its exports, the inputs the realm checked at publish, and its graph keeps the result. A formula that fails to bind at load is a load error; the publish checks make that unreachable in normal operation.

### WatchFormula

**Planned for node 2, not built.** V1 has three calls in `formula.skir` instead. `CompleteFormula` gives completions, `DisplayFormula` gives the text with current names, and `ExplainFormula` gives problems and the type of each part. The panel asks again on each edit. The subscription below adds a live value and updates after somebody else's edit.

The panel edits formulas language server style. The realm answers through a live subscription built from the existing search pieces (`search.skir`: a retained job, a snapshot stream, reusing the subscription id cancels the previous job), except that it never reaches `ready`: a `TrackedGraph` observer sends a new snapshot whenever the result changes, for example after another creator renames `base_reward`, until the panel replaces or cancels it. Unsaved panel edits arrive as the existing `OperationWorkingContext`:

```skir
// editor/v1/formula.skir, next to search.skir
method WatchFormula(struct {
  subscription_id: string;          // one per open editor, reused on every keystroke
  input_revision: int64;            // rises per keystroke; echoed back
  location: ValueLocation;
  source: string;
  caret: int32?;                    // UTF-16; completions only when set
  working: OperationWorkingContext; // unsaved panel edits
  catalog: CatalogGeneration;
}) streams FormulaUpdate

enum FormulaUpdate {
  snapshot: FormulaSnapshot;
  stale_observation_error: StaleAuthoringObservation;
  unavailable_error: [Diagnostic];
  internal_error: InternalError;
}

struct FormulaSnapshot {
  subscription_id: string;
  input_revision: int64;            // the panel drops snapshots older than its latest keystroke
  display: string;
  references: [FormulaReference];
  diagnostics: [Diagnostic];        // TextSpan details
  result_type: TypeUse?;
  value: DataValue?;                // pure formulas only
  completions: [FormulaCompletion];
}

struct FormulaCompletion {
  label: string;
  kind: enum { value, function, type, keyword, local };
  detail: string;                   // the type, such as "Int"
  insert: string;
  replace: TextSpan;                // the text the completion replaces
}

method FormulaHover(struct { subscription_id: string; position: int32; })
  -> struct { text: string; span: TextSpan; }?
method CancelFormulaWatch(struct { subscription_id: string; })
```

Hover is a separate call answered from the subscription's computed state, because the pointer moves far more often than the text changes (the language server protocol separates them too). The snapshot carries no references for saving; the realm fills those while preparing the save.

Snapshots are computed by `scopeAt` and `check` over the unapplied text. All text positions in formulas (`FormulaReference.at`, the cursor, diagnostic and completion ranges) count UTF-16 code units, the native string index of Dart and Kotlin and the language server protocol default. `display` is the text with current names and `references` are its ranges, used for highlighting and saved with the text; until the first snapshot arrives the editor shows the stored `source`. A deleted target keeps its old name, underlined with its error. For a pure formula the snapshot also carries its value, evaluated through the same query graph (`total` shows `= 70`); a stored or live formula shows that it needs a player until live values per protagonist exist. There is one checker, in Kotlin. The panel stays thin and may filter the last completion list locally while the next snapshot arrives.

### Formula checks

A stored value also passes the checks of its own Kotlin type while it is written (`StoredValues.kt`): a `TimeRange` that ends before it starts, or a day that does not exist, is one `value_refused` finding at that value, in the words the type throws, and blocks publication. A value that holds a formula is checked when the formula runs.

Formula findings go through the existing `RealmCheckProvider` and are computed through the query graph. Errors block publication: type errors (unhandled union kinds, non exhaustive `when`), formulas that need engine or stored data in realm run fields, keys not fillable from scope, and `dynamic()` cycles. The full checks list is in [live-data.md](live-data.md).

Errors keep one type, `Diagnostic`, for saved findings (`FindingSet`) and live editor snapshots alike. Designed, not built: a diagnostic points at a field plus optional typed detail that the field's editor understands. Today it holds only the place of the field, and `ExplainFormula` gives the text ranges.

```diff
+ struct DiagnosticAnchor {
+   at: ValueLocation = 0;
+   detail: DataValue? = 1;     // a value of a declared type, such as TextSpan
+ }
  struct Diagnostic {
    ...
-   primary: ValueLocation? = 5;
-   related: [ValueLocation] = 6;
+   primary: DiagnosticAnchor? = 5;
+   related: [DiagnosticAnchor] = 6;
  }
```

```kotlin
@TypewriterType(id = TEXT_SPAN_TYPE_ID)
data class TextSpan(val start: Int, val end: Int)   // UTF-16 units

report(at = total.value, detail = TextSpan(14, 19), message = "`bonus` is unknown")
```

- An editor renders the detail types it knows (the formula editor underlines a `TextSpan`) and highlights the whole field for any other, which is the behavior without detail.
- Detail types are ordinary declared types, so later layers and extensions add their own (a moment on a cinematic track, a corner of a region) without changing the core contract. A closed `enum DiagnosticDetail` was rejected for that reason. Precedent: the language server protocol's `data` and SARIF's property bag, both untyped.
- While a formula editor is open, its live diagnostics replace the saved findings for that field; the check list and closed fields show saved findings, and the next check run after a save makes them agree.

## Syntax summary

The base is Kotlin. The full tour, with examples, is in [../vision/formulas.md](../vision/formulas.md). Summary:

| Area | Rule |
| --- | --- |
| Control flow | Every construct is an expression (`if`, `when`, blocks); a block's value is its last line |
| Conditionals | `if (c) a else b` and the ternary `c ? a : b`; `?.` and `?:` stay single tokens |
| Bindings | `let`, `if let`, `let else`; Rust style shadowing (a new `let` hides the old one from its line on, the type may change) |
| Patterns | Destructuring and guards in `when`: `is Money(amount) if amount > 100 ->` |
| Shorthand | `members.filter(.is_veteran).sumOf(.coins)` |
| Collections | `[riverside, hilltop]`, `[sword: 50]`, `in`; indexing returns nullable |
| Ranges | `10..49` is an `IntRange` (decided 2026-11-08), its own standard type as in Kotlin, never a list (`0..2 == [0, 1, 2]` is a type error): `in` and `isEmpty()` read its bounds `first` and `last` only, so a range costs no steps until it is walked. `map`, `filter`, `count`, `any`, `all`, `sumOf` and `fold` walk it, calling their lambda once per item; `toList()` costs a step per item and fails with StepLimit before building a list longer than the steps left. A range displays as `1..5`. Only Int ranges exist, since `..` takes Int bounds |
| Calls | Named and default arguments, trailing lambdas; no `with` (no member scope) |
| Functions | Local functions `let double(x: Int) = x * 2` (recursion works); lambdas `{ x -> }`, `it`, `_`, `{ (k, v) -> }` |
| Comparisons | Chained `0 < x < 10`; `==` is structural only; `Float` and `Double` compare by IEEE 754 in `==` and `<` (`-0.0 == 0.0`), and a `Decimal` has one form without trailing zeros, so `1.10` and `1.1` are one value to `==`, `in`, `distinct` and map keys |
| Logic | `&&`, `\|\|`, `!` plus `and`, `or`, `not` |
| Change lines | `=`, `+=`, `-=`, `*=`, `/=`, `?=` (set if absent), `require(cond, msg)` |
| Loops | None; ranges, `map`, `forEach` (returns all changes in change fields), `fold` |
| Literals | Raw strings `"""..."""`; numbers `1_000`, `0.5`, `1e3`, typed by context |
| Lines | A newline ends a line; `;` optional; comments `//`, `/* */`, doc comments `///` shown in autocomplete and hover |
| Not included | `!!`, `x with { }` |

Keywords: `let`, `record`, `union`, `context`, `if`, `else`, `when`, `is`, `in`, `as?`, `and`, `or`, `not`, `true`, `false`, `null`.

## Text templates

A string template is sugar for a function call, and the expected type picks which `template` provider applies:

```
"a${x}b"   means   template(listOf("a", x.interpolate(), "b"))
"${coins:#,###}"   means   coins.format("#,###").interpolate()
```

- The stdlib provides `template` for `String`; the Minecraft capability provides it for `RichText` (MiniMessage).
- The core `interpolate` (`CoreFormulas`, not a provider) takes any value, null included, and shows it as creator text: null and every scalar exactly as a rule template shows them, a list as `[a, b]`, a map as `[k: v]`, a record as `Reward(gold = 5)`, a case by its name, a `Ref` as its target's name. A more specific `interpolate()` provider wins by overload ranking and decides how its type enters text. `RichText` escapes tags by default, so player input cannot inject tags; `RichText.interpolate()` keeps them. Types can render richly (`Item.interpolate()` with hover).
- A `template` whose parts are not text tells what the creator wrote from what a hole gives: written text enters as `"a".markup()`, and a value through the `interpolate()` that makes that part, or as its creator text when its type has none. A text without holes is a template too where such a type is expected. An argument of a call takes the type of its parameter, and when overloads take both a String and such a type, the String wins.
- For `RichText` a hole is read where it stands. In text a value is escaped. In a tag it stays inside its argument and must suit it: a colour, a key, a page number. In a command it is one plain word or part of a quoted text, and it never picks the command. In a web address it is encoded. A value that does not suit its place fails the formula with what the tag takes.
- A `RichText` value enters as `<embed:'...'>`, a tag of ours that reads its argument on its own, so an open tag or a `<reset>` in it ends with it. `text.format()` reads a String as MiniMessage.
- A `RichText` cannot hold a `§` code, because MiniMessage refuses to read one. A String that holds a `§` fails the formula instead of losing the sign, because the game would read it as formatting even in plain text.
- A chain sends one with the Rich Message Action, through the Minecraft trait `HasRichChat`. `HasChat` stays plain text for every platform.
- Copying a component from the game picks the shortest MiniMessage that reads back as the same text, and refuses the copy when there is none.
- The template editor highlights holes, renders MiniMessage, and runs `WatchFormula` inside holes.

`RichText` is a MiniMessage string, and Adventure handles it at the edges (decided 2026-11-05). Adventure runs without Paper, and engines on other platforms have it too, so a typed tree of our own would add code without adding support. New text features arrive with a library bump. This is the one deliberate exception to [owning game data as typed records](minecraft-types.md#components): the string is the readable language creators write, like a formula, and is not tied to a game version.

```kotlin
@TypewriterType(id = RICH_TEXT_TYPE_ID)
@JvmInline @Serializable
value class RichText(val text: String)

object RichTextBridge : Bridge<RichText, Component> {
    override fun toPlatform(value: RichText) = miniMessage.deserialize(value.text)
    override fun fromPlatform(platform: Component) = RichText(miniMessage.serialize(platform))
}
```

- **Tested on MiniMessage 4.20, without Paper:** 20 of 20 kinds of text survived the trip to a string and back, including click, hover, translations, key binds, scores, selectors, NBT, shadow, and font. A gradient stays a gradient. Player text is escaped, so it cannot inject tags. One parse took 11 microseconds.
- **Library versions differ by release:** Paper bundles Adventure 4.20 on 1.21.4, 4.26 on 1.21.11 and 26.1.2, and 5.1 on 26.2. The stored string does not depend on them, and each release compiles its own [bridges](generated-types.md#supported-versions).
- **A newer tag on an older server** shows as plain text: `<sprite:x>` stayed literal in the test.
- **A server says which tags it lacks:** each one reports them, and content that uses such a tag gets a warning that names the server. It never blocks publication, since the text still shows. Between Adventure 4.20 and 5.2 only `<sprite>` and `<head>` are new. A formula whose value depends on where it runs gets no warning.
- **The panel previews a plain message:** the Realm reads the MiniMessage and gives styled runs, so Dart needs no parser. The Paper tests hold that reading to Adventure's own. When servers know different tags, it shows each look under the names of its servers. A server that never reported could show either, so then the newest and the oldest look are both there, with why. Clicks, hovers, fonts, shadows and pride colours are left out, and a translation or key bind shows as its name.
- **Not proven:** a hover item with components may depend on the game version.

Entry authors only declare the field:

```kotlin
val text: Var<RichText, PlayerContext>
```

Text the protagonist sees is live: a display derive reads it, so it follows stored data and hot publish.

## Where formulas run

The same rule as handlers: the types a function touches decide its kind.

| Kind | Touches | Can run on |
| --- | --- | --- |
| Pure | Plain values, content | Realm and engines |
| Stored | Stored values | Anywhere stored data is reachable |
| Live | Mirrors, through their [readers](live-data.md#reading-a-mirror-in-a-formula) | Any engine; a value held elsewhere crosses |

Only context parameters reach stored or live data: identities such as `protagonist` and `engine: Engine` (the neutral identity of the server a formula runs on) carry the stored and live members. A provider that reads stored or live data without such an input declares it as a context parameter (`context(engine: Engine) fun papi(name: String)`); KSP cannot see function bodies, so this is a declaration it trusts. A formula's kind therefore follows from its context: `Var<Map<String, V>, PublishScope>` and `Var<Type, TypeScope>` provide no context parameters, so their formulas are pure by construction, and `Var<String, PlayerContext>` can reach anything its context provides. A function type needs no kind marker. KSP still reads each provider's kind from its signature, and the realm computes a formula's kind while typing to decide where it can run. The realm can evaluate formulas that need no engine type.

### What a formula reads

A formula is identified by what it reads, not by who asked (decided 2026-11-04). This is memoization on formulas and parts of formulas, and it matches mirrors and derives, which are identified by their keys and parameters.

```kotlin
// Computed by the checker at publish, for each formula and part.
data class FormulaReads(
    val context: Set<String>,            // protagonist, considered
    val providers: Set<String>,          // health, now, random
    val stored: Boolean,                 // reads stored data
    val live: Boolean,                   // reads live values
    val outputs: Set<FormulaOutput>,     // what it reads of the chain
    val engines: Set<FunctionParameterUse>,
    val reported: Boolean,               // reads what a server last reported
)

val kind = strongest(reads.providers)
val key = FormulaKey(part, valuesOf(reads.context))
```

- **Shared by construction.** `now.hour >= 20` is computed once for 500 players, the same text in three entries is one memo per subject, and `is_veteran(protagonist)` is one memo per protagonist across all its callers. `random` reads its run, so it stays per subject with no rule of its own.
- **Built as `Evaluate(at, context)`.** The value query is keyed by the value's location and the values of the context its formula declares, so readers that hold other context share one result. A formula is evaluated only when every context slot it declares or reads is given; the realm gives none, so it evaluates pure formulas only, and a reader that fills the context, as an engine does, gets one result per distinct value.
- **Where a memo sits.** At a whole formula, at a `Definition` call, and at the largest part that drops a context read. In `protagonist in considered.sortedBy { it.protagonist.coins }.take(10)`, the sorted part has one memo per audience and each player has a tiny combine. A single combine is not tracked, because tracking it costs more than redoing it.
- **Known at publish.** Every formula is published content, so the checker knows what each one can read. A branch or a function value counts as the union of what it can read. Which keys a list reads (`it.protagonist.coins`) follows from the list's values at run time, and the graph tracks those.
- **What follows from it.** A formula's kind, what rechecks on a timer (only what reads `now`), what is polled (`papi`, only where read), and which writers run before a chain.
- **A provider's signature is its contract** (decided 2026-11-04). KSP cannot see a body, so a Kotlin provider that reads something its signature does not declare is memoized on what it declares and may run only once. That is a bug in the extension, not something core guards against.

### Interpreter

The formula interpreter lives in the `formula` module (`runtime/formula`), which the realm and `engine-core` depend on. It depends on `typewriter-api`. It parses text, checks, binds names, runs `dynamic()`, evaluates, and caches outcomes. What extension code and generated providers use lives in `typewriter-api` under `formula/`: `FormulaFunction` and `GeneratedFormulaProvider` (`FormulaFunction.kt`), the `dynamic()` hooks (`Dynamic.kt`), the evaluation values (`FormulaValues.kt`), and `Var`, `Formula`, `FormulaReference` and `TextSpan` (`FormulaModel.kt`). Read tracking is one component in this module, `TrackedGraph`: inputs, memoized queries that record their reads, early cutoff, revisions, `fork` overlays, and observers that, after each batch of input changes, recheck watched queries and report changed results. The realm uses it as the query graph (inputs from `AuthoringViewDelta`, results pulled). The engine and the realm share one set of value queries (decided 2026-12-04): the value table (`RecordValues`) and the evaluation queries (`FormulasOf`, `CheckFormula`, `Evaluate`, `NamedAs`, `TypeValueOf`) live in `runtime/formula` (package `formula.values`) over any `ValueSource`, a source of records that says per query run how its records, values, catalog, names and exports are read (`ValueReads`), so each answer is a tracked read of that source. The realm's view is one source (`RealmValueReads`: facts of the view, names through the formula scopes, exports through the hooks); an engine's applied publication is another (`EngineState`). The engine sets inputs from hot publish and later from `Changed<X>`, and observes queries to drive demand and watched formulas, as Jane Street's Incremental does with observers ([live-data.md](live-data.md#formula-changes)); a handler's read is inline and stores nothing in the graph. The realm's graph keeps every result it computed; an engine's graph is built to forget a result once its demand ended, after the grace ([query-graph.md](query-graph.md#demand)). The realm part, the shared value queries and the engine's inputs and observers are in V1.

Values during evaluation have one form per type, code or content: catalog scalars use the Kotlin type KSP maps them from (`Int` is `kotlin.Int`, `Decimal` is `BigDecimal` without trailing zeros, wherever it enters: literal, stored value or provider result), `null` is `null`, functions are closures, a reference is its `Ref` (equal when it points at the same resource), every record is a `RecordValue` (its applied `TypeUse`, field keys expanded, and its fields by name), and an enum case or a value class is a `NamedValue` (its type and inner value). A Kotlin instance of a code record exists only inside a provider call: the generated provider converts each position at its concrete type through the record's native binding (`FormulaCall.intoKotlin`, `fromKotlin`), so `Box<Npc>` crosses a provider and a content record stays its `RecordValue` in a Kotlin slot. A stored `Var` or function typed value not yet read is `Deferred` and is evaluated where a formula uses it. The realm reads stored `DataValue` into these values through one schema walk that fit inspection shares. How evaluation records its reads, which change signal each read kind has, and the `Watched<T>` mirror are in [live-data.md](live-data.md#formula-changes).

## Time and randomness

`now` is fixed per evaluation. In a `Changes` field the engine's prediction uses the engine's clock, and the realm's evaluation uses the realm's clock, also on each retry after a conflict. The committed value replaces the predicted one, so the stored time is the realm's ([stored-data.md](stored-data.md#transactions)).

A formula has a time only where it runs:

- **While it is written**, the realm has no time to give, so a formula that reads the clock gets no answer and no finding. Values that read each other are found anyway, because the moment cannot change that. So are its fixed values, such as `Date(2026, 2, 30)` or a time zone nobody knows: each part that builds a value and reads nothing is run on its own, also in changes, in function bodies and where the formula reads a player.
- **An entry's field** takes the engine's time once per read. Everything that read evaluates sees the same one.
- **A book's condition, an audience's criterion and a watched formula** are kept, so they read the time in whole seconds. The engine brings that up to date each second, only while one of them reads it.
- **A `Changes` field** is predicted at the time its write was admitted, however often it is predicted again.
- **A maintained stored result** takes the realm's time when an input changes. It is not worked out again as time passes; a stored deadline does that.

What reads the clock is found by running it: an evaluation starts without a time, and only one that asks for it runs again with one. So a value that never looks at the clock keeps one result however often it is read.

In Kotlin a formula function marks an `Instant` parameter with `@EvaluationTime`. Formulas do not see that parameter; each call receives the time of its evaluation. Times and durations count whole milliseconds. A result between two rounds to the nearest, and a day is always 24 hours.

The calendar has three types: `Date`, `DayOfWeek` and `TimeZone`. Whatever asks for local time takes a zone and uses UTC without one, never the zone of the machine: `today`, `tomorrow`, `now.date`, `now.hour`, `now.dayOfWeek`, `now.month`, `now.nextMidnight`. A day in a zone can last 23 or 25 hours, so `now.nextMidnight` is not `now + 24.hours`.

```
today != lastClaimed
now.hour(TimeZone("Europe/Amsterdam")) >= 20
now.dayOfWeek >= Saturday
```

Choices by chance have one rule (decided 2026-11-04):

```
seed   = (run, place)   // place: the field's value_location, so list items differ
random = the next number from one stream per evaluation
```

A write is one evaluation of all its changes, so its seed is its run alone.

```
loot += [sword, bow, shield].randomOrNull() ?: sword
coins += chance(0.1) ? 100 : random(1, 10)
prize = [common, rare].weightedRandomOrNull { it.weight }
[a, b, c, d].sample(2)
```

`random` includes both ends. A weight of 0 or less is never chosen, and choosing from nothing gives null. In Kotlin a formula function marks a `Random` parameter with `@EvaluationRandom`, as it does for the time.

So rechecking a field gives the same result, and two calls in one formula differ. Only the run differs per context:

| Where | Run | Rolls again |
| --- | --- | --- |
| Chain field (`InteractionContext`) | The chain's seed record | New chain |
| Member field (`PlayerContext`) | The seed record plus the member | Per member |
| `Changes` field | The write's id alone: one stream for the whole write | Every write |
| `Candidate` field | The event's `OccurrenceId` | Every event |
| Function definition | The caller's stream | As the caller |
| Watched formula | The subject; today none, so its place only | Per subject, then never. Today everybody gets the same roll |
| `PublishScope`, `TypeScope`, a constant `Definition` | None: place only | Never |

- **A fresh roll on purpose** is stored through a `Changes` field. Each write rolls again, also in a looping chain.
- **Prediction and decision agree.** The engine makes the write's id when it captures the write and sends it along, so the first look at what the write reads, each prediction, a restart and the realm's tries all roll the same. A handler the realm runs takes the key of its stored work, which survives retries and restarts, so each key of a durable event rolls its own number.
- **Engines agree.** An event keeps its `OccurrenceId` on every engine it is sent to or observed by, so their `Candidate` fields and the chains it starts roll alike. What a rule emits is a new event on each engine that runs the rule, and rolls anew.
- **Places that never roll again** allow `random`, and the realm reports a `rolled_once` warning on the formula, also when it calls a function that rolls. The roll is stable across publishes, and the preview shows the real value. What an entry keeps for a player counts as such a place too: a watched formula (its entry type is a `WatchedEntry`), a stored variable's formulas and an audience's criterion. They roll from their place alone today, although node 8 is built, so everybody gets the same roll.
- **Nothing rolls while it is written.** The realm has no run to give a field that rolls per chain or event, so it gets no answer and no finding, as with the time.
- **Kotlin** transaction functions use `tx.random`, the same stream the `Changes` they apply draw from. A handler on `Triggered<E>` uses `random()`, which rolls again at every step of the chain, so a loop back into a random gate can end by chance ([events-and-handlers.md](events-and-handlers.md#the-seed-of-a-chain)).
- **Not for secrets.** The numbers are predictable from the seed. They come from SplitMix64 over a SHA-256 of the seed. A test pins what each kind of draw makes of them, so a Kotlin upgrade that changes one is noticed.

## Formula starts

A formula can start a chain: when a condition turns true, or whenever a formula's output changes. Both are `Changed<Watched<T>>` ([live-data.md](live-data.md#formula-changes)).

## Open

- **Filling by name for a function about a broader type.** A receiver that is an identity is called after its type, so a function about a broader identity, such as `Identity`, has a parameter `identity`, which a chain's `protagonist` does not fill. A receiver that is no identity has no name to fill. Both need the dot. Open is only whether such a function may choose a name for its receiver.
- `XDraft` modeling of invalid values: confirmed by the roadmap survey (`Availability`), but its fit for `dynamic()` is not yet verified in code.
- Provider override details: whether a same name function replaces a generated member and how `hidden` hides one.
- Where cross resource diagnostics from `dynamic()` are produced.
- Editor design for function type parameters in the panel.
- A book variable named like a book member (`pages`): which wins, or whether the name is refused.
- Inside a chapter: `page.chapter` is a `HierarchyPath`, and a provider for "this chapter or below" is not designed.
- Link queries: reading through a `Ref` (`it.name`) and `is` as an expression are built. Open is whether `it is StepEntry` on a `Ref` asks about its target, and how a `filter` with `is` gives a list of the narrower type, since only `if` and `when` narrow today.
- How often a `follow` over very many stored values is worked out again, and what limits it beyond the ordinary step limit.
- Live formula values per protagonist in the panel (vision item) have no design yet.
